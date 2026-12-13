extends SceneTree
## Headless movement / combat / armor / stage / save tests.
## Run: godot --headless --fixed-fps 60 --path game -s res://tests/run_tests.gd

const Player = preload("res://scripts/player/player.gd")
const Level = preload("res://scripts/level/level.gd")
const Breakable = preload("res://scripts/level/breakable.gd")
const Shockwave = preload("res://scripts/combat/shockwave.gd")
const Walker = preload("res://scripts/enemies/walker.gd")
const WeaponShot = preload("res://scripts/combat/weapon_shot.gd")
const EnemyShot = preload("res://scripts/combat/enemy_shot.gd")
const InputSetup = preload("res://scripts/core/input_setup.gd")
const PlayerShot = preload("res://scripts/combat/player_shot.gd")
const ArmorFx = preload("res://scripts/fx/armor_fx.gd")
const Afterimage = preload("res://scripts/fx/afterimage.gd")
const SpriteFx = preload("res://scripts/fx/sprite_fx.gd")
const SpriteVisual = preload("res://scripts/player/sprite_visual.gd")
const Explosion = preload("res://scripts/fx/explosion.gd")
const ArmorData = preload("res://scripts/armor/armor_data.gd")
const PreviewPuppet = preload("res://scripts/player/preview_puppet.gd")
const SaberAttack = preload("res://scripts/player/saber_attack.gd")

const FLOOR := Rect2(-400, 100, 1200, 32)
const N := "neutral"

var _pass := 0
var _fail := 0


func _initialize() -> void:
	InputSetup.register()
	_run_all.call_deferred()


func _run_all() -> void:
	await test_landing()
	await test_walk_speed()
	await test_jump_height()
	await test_jump_cut()
	await test_dash_distance()
	await test_dash_jump_reach()
	await test_wall_slide()
	await test_single_wall_climb()
	await test_buster_limit()
	await test_charge_levels()
	await test_iframes()
	await test_shot_hits_wall()
	await test_rigs()
	await test_shoot_stances()
	await test_slash_motions()
	await test_visual_contracts()
	await test_attack_followups()
	await test_attack_motion_fixes()
	await test_shot_origin()
	await test_crouch_shots()
	await test_saber_reach()
	await test_hazards()
	await test_air_dash()
	await test_flight()
	await test_glide()
	await test_dash_chain()
	await test_damage_taken()
	await test_defense_shield()
	await test_brave_saber()
	await test_rapid_and_rifle()
	await test_breaker()
	await test_boost_drive()
	await test_brave_dive()
	await test_barrier()
	await test_snipe()
	await test_armor_shot_looks()
	await test_afterimages()
	test_armor_fx_strips()
	await test_level_file()
	await test_prism_stage()
	await test_boss()
	await test_party_swap()
	await test_party_visuals()
	await test_character_down()
	await test_tag_combo()
	await test_saber_styles()
	await test_saber_crush_breaks_wall()
	await test_parry()
	test_slash_crescents()
	await test_saber_sparks()
	await test_echo_aim_and_hover()
	await test_echo_copy_mini()
	await test_weapons()
	await test_boss_weakness()
	await test_gimmicks()
	await test_ultimate()
	test_stage_registry()
	await test_all_stages()
	test_save_roundtrip()
	print("\n%d passed, %d failed" % [_pass, _fail])
	quit(1 if _fail > 0 else 0)


# --- collision regression tests -------------------------------------------------------

func test_shot_hits_wall() -> void:
	var w := _world([FLOOR, Rect2(60, 40, 16, 60)])
	var p = await _grounded(w)
	p.in_shoot = true
	await _frames(2)
	p.in_shoot = false
	await _frames(25)
	_check(_count_shots(0) == 0, "tap shot stops at a wall (moving Area2D vs StaticBody2D)")
	await _free(w)


## IX, SABLE and ECHO are part rigs posed at run time (art/characters/<id>/rig.json,
## tools/export_rigs.gd). Every variant must load and pose every frame, with the weapon
## arm put away and held out, as one composed picture. ECLIPSE is a part rig as well
## (posed by its boss, eclipse_rig_test.gd); its old frame sheet still loads through
## sheet() for the tests that read its tables.
func test_rigs() -> void:
	var cast := {"ix": ArmorData.ARMORS, "sable": ["default"], "echo": ["default"]}
	# The exported rigs follow the shared pose table (tools/sprites/anims.gd): every
	# frame and animation of it, re-exported whenever it grows.
	var table: Dictionary = load("res://tools/sprites/anims.gd").build()
	for id in cast:
		var rig: Dictionary = SpriteVisual.rig(id)
		var frames: int = int(rig.get("frame_count", 0))
		var names: Array = rig.get("anims", {}).keys()
		names.sort()
		var want_anims: Array = table.anims.keys()
		want_anims.sort()
		_check(not rig.is_empty() and frames == table.frames.size() and rig.variants == cast[id] and names == want_anims,
				"%s has a part rig (%d variants, %d of %d frames, %d of %d animations)" % [id.to_upper(),
				rig.get("variants", []).size(), frames, table.frames.size(), names.size(), want_anims.size()])
		var bad := []
		var posed := 0
		for v in cast[id]:
			var entry: Dictionary = rig.rigs[v]
			var parts: Array = entry.parts
			var arm = entry.arm
			# Tables: one row per frame, one transform per part, anchors per frame.
			if entry.frames.size() != frames or entry.shoulder.size() != frames or entry.muzzle.size() != frames:
				bad.append([v, "tables"])
				continue
			var puppet := PreviewPuppet.new()
			puppet.shoot_pose_timer = 0.0
			var vis = SpriteVisual.new()
			vis.player = puppet
			vis.character = id
			if id == "ix":
				vis.part_armor = ArmorData.set_loadout(v)
			root.add_child(vis)
			await process_frame
			var group = vis._rig
			if not (group is CanvasGroup) or not (group.material is ShaderMaterial):
				bad.append([v, "not composed as one image"])
			# What must show: everything but weapon-only parts; with the arm out, the arm's
			# own parts instead of the rest of the near arm.
			var plain := 0
			var armed := 0
			var arm_names := []
			var keep := []
			if arm != null:
				keep = arm.keep
				for ap in arm.parts:
					arm_names.append(ap.name)
			for part in parts:
				if part.layer != "weapon":
					plain += 1
				if arm == null:
					armed = plain
				elif arm_names.has(part.name) or (part.layer != "weapon" and (part.layer != "near_arm" or keep.has(part.name))):
					armed += 1
			var atlas: Texture2D = SpriteVisual.rig_atlas(id, v)
			for fi in frames:
				if entry.frames[fi].size() != parts.size():
					bad.append([v, fi, "row"])
					continue
				for out in [false, true]:
					var shown: int = vis.pose_frame(fi, out, 0.7)
					var want := armed if out else plain
					var ok: bool = shown == want and vis.frame == fi
					for s in group.get_children():
						if not (s is Sprite2D) or not s.visible:
							continue
						# Every part shows the shipped hero colours (Afterimage.part_material()).
						ok = ok and s.texture != null and s.position.is_finite() and is_finite(s.rotation) \
								and s.scale.x > 0.0 and s.scale.is_finite() and s.material == Afterimage.part_material()
						if s.texture == atlas:
							ok = ok and Rect2(Vector2.ZERO, atlas.get_size()).encloses(s.region_rect)
					var sh: Vector2 = vis.shoulder_right()
					var mz: Vector2 = vis.muzzle_right()
					ok = ok and sh.is_finite() and mz.is_finite() and sh.length() < 80.0 and mz.length() < 80.0
					if arm != null:
						# The muzzle table is the shoulder plus the weapon arm's tip.
						var tip := Vector2(entry.shoulder[fi][0] + arm.tip[0], entry.shoulder[fi][1] + arm.tip[1])
						ok = ok and tip.distance_to(Vector2(entry.muzzle[fi][0], entry.muzzle[fi][1])) < 0.01
					if ok:
						posed += 1
					else:
						bad.append([v, fi, out, shown, want])
			vis.queue_free()
			await process_frame
		_check(bad.is_empty() and posed == cast[id].size() * frames * 2,
				"%s rig poses every frame of every variant, arm in and out (%d poses, bad %s)"
				% [id.to_upper(), posed, str(bad.slice(0, 3))])
	# Every IX armor holds out a weapon arm while shooting. Ranger's arms are rigid with
	# the torso (rifle in both hands): its weapon arm is the near arm and rifle as drawn,
	# torso upright, like the old buster sprite, so shots leave the drawn barrel.
	var armless := []
	for v in ArmorData.ARMORS:
		if SpriteVisual.rig("ix").rigs[v].arm == null:
			armless.append(v)
	var rifle_arm := []
	for ap in SpriteVisual.rig("ix").rigs["ranger"].arm.parts:
		rifle_arm.append(ap.name)
	_check(armless.is_empty() and rifle_arm == ["n_fore", "n_upper", "rifle"],
			"every IX armor has a weapon arm, Ranger's carries the rifle (%s, %s)" % [str(armless), str(rifle_arm)])
	# The HUD face crop lies inside the atlas.
	var faces_ok := true
	for id in cast:
		for v in cast[id]:
			var head: Dictionary = SpriteVisual.rig(id).rigs[v].head
			var r: Array = head.get("rect", [0, 0, 0, 0])
			var size: Vector2 = SpriteVisual.rig_atlas(id, v).get_size()
			faces_ok = faces_ok and r[2] > 0 and r[3] > 0 and r[0] >= 0 and r[1] >= 0 \
					and r[0] + r[2] <= size.x and r[1] + r[3] <= size.y
	_check(faces_ok, "every rig variant has a HUD face crop inside its atlas")
	# Every part's rect keeps at least two clear texels round its opaque pixels, so
	# filtering a turned part never picks up a neighbour in the atlas (the PNG is read
	# from disk: imported textures have no pixels in headless runs).
	var padded := 0
	var tight := []
	for id in cast:
		for v in cast[id]:
			var entry: Dictionary = SpriteVisual.rig(id).rigs[v]
			var img := Image.load_from_file(ProjectSettings.globalize_path("res://art/characters/%s/%s" % [id, entry.atlas]))
			for part in entry.parts:
				var r := Rect2i(part.rect[0], part.rect[1], part.rect[2], part.rect[3])
				var clear := true
				for y in r.size.y:
					for x in r.size.x:
						if (x < 2 or y < 2 or x >= r.size.x - 2 or y >= r.size.y - 2) \
								and img.get_pixel(r.position.x + x, r.position.y + y).a > 0.0:
							clear = false
				if clear:
					padded += 1
				else:
					tight.append("%s/%s/%s" % [id, v, part.name])
	_check(tight.is_empty() and padded > 0, "every atlas part has two clear texels of padding (%d parts, tight %s)"
			% [padded, str(tight.slice(0, 3))])
	# Pixel art (2 texels per unit) is sampled nearest, denser art linearly.
	var filters_ok := true
	for id in cast:
		var probe = SpriteVisual.new()
		probe.player = PreviewPuppet.new()
		probe.character = id
		root.add_child(probe)
		await process_frame
		var density: float = float(SpriteVisual.rig(id).rigs[probe._variant].density)
		filters_ok = filters_ok and probe._rig.texture_filter == SpriteVisual.texel_filter(density)
		probe.queue_free()
	_check(filters_ok and SpriteVisual.texel_filter(2.0) == CanvasItem.TEXTURE_FILTER_NEAREST
			and SpriteVisual.texel_filter(6.0) == CanvasItem.TEXTURE_FILTER_LINEAR,
			"rig parts are filtered by their art density (nearest for pixel art, linear above)")
	# An armor swap switches atlas and tables together, and the anchors follow at once.
	var puppet := PreviewPuppet.new()
	var vis = SpriteVisual.new()
	vis.player = puppet
	root.add_child(vis)
	await process_frame
	var neutral_parts: int = vis._parts.size()
	var neutral_muzzle: Vector2 = vis.muzzle_right()
	vis.part_armor = ArmorData.set_loadout("ranger")
	var ranger_muzzle: Vector2 = vis.muzzle_right()
	await process_frame
	await process_frame
	var ranger_rig: Dictionary = SpriteVisual.rig("ix").rigs["ranger"]
	_check(vis._variant == "ranger" and vis._parts.size() == ranger_rig.parts.size() and vis._parts.size() != neutral_parts
			and vis._parts[0].texture == SpriteVisual.rig_atlas("ix", "ranger") and ranger_muzzle.x > neutral_muzzle.x + 1.0,
			"armor swap changes the rig's atlas, parts and muzzle together (%d -> %d parts)"
			% [neutral_parts, vis._parts.size()])
	vis.queue_free()
	# ECLIPSE is a part rig now too (its boss poses it, eclipse_rig_test.gd): the
	# visual loads it in rig mode; its old frame sheet still reads through sheet().
	var sheet: Dictionary = SpriteVisual.sheet("eclipse")
	var old = SpriteVisual.new()
	old.player = PreviewPuppet.new()
	old.character = "eclipse"
	root.add_child(old)
	await process_frame
	await process_frame
	_check(not SpriteVisual.rig("eclipse").is_empty() and sheet.meta.layers.size() == 2
			and old.shoulder_right().is_finite() and old.pose_frame(3) > 0,
			"ECLIPSE loads as a part rig; its old frame sheet still reads")
	old.queue_free()
	await process_frame


## Shots leave the drawn weapon: IX's from the buster fist of the armor worn (well
## above the old shot line, which stays in reach for short enemies), ECHO's from the
## pistol barrel.
func test_shot_origin() -> void:
	var w := _world([FLOOR])
	var p = await _grounded(w)
	await _frames(3)
	var m: Vector2 = p.visual.muzzle_right()
	p.in_shoot = true
	await _frames(2)
	p.in_shoot = false
	var shot = null
	for s in get_nodes_in_group("player_shot"):
		shot = s
	_check(shot != null and absf(shot.position.y - (p.position.y + m.y)) < 1.5 and m.y < -20.0,
			"IX's shot leaves the drawn buster (muzzle %s)" % str(m))
	_check(shot != null and absf(shot.reach - (p.MUZZLE.y - m.y)) < 1.5, "IX's shot keeps the old shot line in reach")
	await _free(w)
	w = _world([FLOOR])
	p = await _grounded(w)
	p.setup_party(["echo"], 16)
	await _frames(3)
	var want: Vector2 = p.attack.muzzle(Vector2(p.visual_facing(), 0))
	p.in_shoot = true
	await _frames(2)
	p.in_shoot = false
	shot = null
	for s in get_nodes_in_group("echo_shot"):
		shot = s
	_check(shot != null and absf(shot.position.y - (p.position.y + want.y)) < 1.5 and want.x > 10.0,
			"ECHO's shot leaves the pistol barrel (muzzle %s)" % str(want))
	_check(shot != null and absf(shot.position.y + shot.reach - (p.position.y - 15.0)) < 1.5,
			"ECHO's level shot keeps the old shot line in reach")
	await _free(w)


## Down on the ground crouches: no walking, a low hurtbox, and IX's / ECHO's shots
## sweep the ground in front, so a crawler on the floor is hit (standing shots pass
## over it).
func test_crouch_shots() -> void:
	for who in ["ix", "echo"]:
		var hits := []
		for crouch in [false, true]:
			var w := _world([FLOOR])
			var p = await _grounded(w)
			if who == "echo":
				p.setup_party(["echo"], 16)
			var foe = Walker.new()
			foe.max_hp = 99
			foe.speed = 0.0
			foe.position = Vector2(60, 100)
			w.add_child(foe)
			p.in_down = crouch
			await _frames(6)
			var x0: float = p.position.x
			if crouch:
				p.in_dir = 1
				await _frames(4)
				_check(p.crouching and absf(p.position.x - x0) < 0.5,
						"%s crouches on Down and does not walk" % who.to_upper())
			p.in_shoot = true
			await _frames(2)
			p.in_shoot = false
			await _frames(30)
			hits.append(foe.hp < 99)
			await _free(w)
		_check(hits == [false, true], "%s's crouch shot hits a crawler on the floor (standing, crouched: %s)"
				% [who.to_upper(), str(hits)])
	# The special weapons the level stops (Freeze Lance, Core Drill) fly from a crouch
	# too: their reach down to the floor meets enemies only, not the floor itself.
	for id in ["freeze_lance", "core_drill"]:
		var w := _world([FLOOR])
		var p = await _grounded(w)
		p.weapons = ["buster", id]
		p.weapon_index = 1
		p.refill_weapons()
		var foe = Walker.new()
		foe.max_hp = 99
		foe.speed = 0.0
		foe.position = Vector2(70, 100)
		w.add_child(foe)
		p.in_down = true
		await _frames(6)
		p.in_shoot = true
		await _frames(2)
		p.in_shoot = false
		var shots: Array = get_nodes_in_group("weapon_" + id)
		var x0: float = shots[0].position.x if not shots.is_empty() else 0.0
		await _frames(8)
		var flying: Array = get_nodes_in_group("weapon_" + id)
		var moved: float = flying[0].position.x - x0 if not flying.is_empty() else 0.0
		await _frames(30)
		_check(p.crouching and shots.size() == 1 and flying.size() == 1 and moved > 12.0 and foe.hp < 99,
				"%s fired from a crouch flies along the floor and hits a crawler (moved %.0f px, hp %d)"
				% [id.to_upper(), moved, foe.hp])
		p.in_down = false
		await _free(w)


## SABLE's slashes reach as far as the big saber trails are drawn, and the combo steps
## forward.
func test_saber_reach() -> void:
	var w := _world([FLOOR])
	var p = await _grounded(w)
	p.setup_party(["sable"], 16)
	var near = Walker.new()
	near.max_hp = 99
	near.speed = 0.0
	near.position = Vector2(46, 100)
	w.add_child(near)
	await _frames(3)
	var x0: float = p.position.x
	p.in_shoot = true
	await _frames(2)
	p.in_shoot = false
	await _frames(20)
	_check(near.hp < 99, "SABLE's first slash reaches a crawler 46 px ahead (hp %d)" % near.hp)
	_check(p.position.x > x0 + 1.5, "SABLE steps forward with the slash (%.1f px)" % (p.position.x - x0))
	await _free(w)


func test_hazards() -> void:
	var w := _world([FLOOR])
	var spikes := Area2D.new()
	spikes.add_to_group("hazard")
	spikes.collision_layer = 32
	spikes.monitoring = false
	var cs := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = Vector2(32, 8)
	cs.shape = shape
	cs.position = Vector2(80, 96)
	spikes.add_child(cs)
	w.add_child(spikes)
	var zone = load("res://scripts/level/damage_zone.gd").new()
	zone.collision_layer = 32
	var zs := CollisionShape2D.new()
	var zshape := RectangleShape2D.new()
	zshape.size = Vector2(4, 60)
	zs.shape = zshape
	zs.position = Vector2(-40, 70)
	zone.add_child(zs)
	w.add_child(zone)
	var p = await _grounded(w)
	var hp0: int = p.hp
	p.in_dir = -1
	await _frames(40)
	_check(p.hp == hp0 - zone.damage, "laser beam zone deals its damage once (hp %d)" % p.hp)
	p.in_dir = 1
	p.invuln_timer = 0.0
	await _frames(90)
	_check(p.state == Player.State.DEAD, "spikes kill on touch")
	await _free(w)


# --- armor tests -------------------------------------------------------------------

func test_air_dash() -> void:
	var w := _world([FLOOR])
	var p = await _grounded(w)
	p.apply_armor("brave")
	p.in_jump = true
	await _frames(12)
	var y0: float = p.position.y
	var x0: float = p.position.x
	p.in_dash = true
	await _frames(11)
	_check(p.position.x - x0 > 30.0 and absf(p.position.y - y0) < 1.0,
			"Brave armor: air dash keeps altitude (dx=%.0f, dy=%.1f)" % [p.position.x - x0, p.position.y - y0])
	p.in_dash = false
	p.in_jump = false
	await _wait_land(p)
	p.apply_armor(N)
	p.in_jump = true
	await _frames(12)
	x0 = p.position.x
	p.in_dash = true
	await _frames(10)
	_check(not p.air_dashing and absf(p.position.x - x0) < 1.0, "no air dash in the basic armor")
	await _free(w)


func test_flight() -> void:
	var w := _world([FLOOR])
	var p = await _grounded(w)
	p.apply_armor("boost")
	p.set_core(100.0)
	p.in_jump = true
	await _frames(30)
	p.in_jump = false
	await _frames(2)
	var y0: float = p.position.y
	p.in_jump = true
	await _frames(20)
	_check(p.position.y < y0 - 15.0 and p.core < 100.0,
			"Boost armor: second jump press flies up and spends core (core=%.0f)" % p.core)
	await _free(w)


func test_glide() -> void:
	var w := _world([FLOOR])
	var p = await _grounded(w)
	p.apply_armor("boost")
	p.in_jump = true
	await _frames(40)
	_check(p.gliding and p.velocity.y <= p.glide_fall_speed + 0.01,
			"Boost armor: holding jump while falling glides (vy=%.0f)" % p.velocity.y)
	await _free(w)


func test_dash_chain() -> void:
	var w := _world([FLOOR])
	var p = await _grounded(w)
	p.apply_armor("boost")
	var x0: float = p.position.x
	p.in_dash = true
	await _frames(10)
	p.in_dash = false
	await _frames(2)
	p.in_dash = true
	await _frames(40)
	var dx: float = p.position.x - x0
	_check(dx > 130.0, "Boost armor: fast dash, re-press chains a second dash (%.0f px)" % dx)
	await _free(w)


func test_damage_taken() -> void:
	var w := _world([FLOOR])
	var p = await _grounded(w)
	var lost := {}
	for armor in [N, "boost", "defense"]:
		p.apply_armor(armor)
		p.invuln_timer = 0.0
		p.state = Player.State.NORMAL
		var hp0: int = p.hp
		p.take_damage(4, p.position.x - 10.0)
		lost[armor] = hp0 - p.hp
		p.heal_full()
		await _frames(2)
	_check(lost[N] == 4 and lost["boost"] == 5 and lost["defense"] == 2,
			"damage taken: basic 4, Boost +25%%, Defense half (%s)" % str(lost))
	await _free(w)


func test_defense_shield() -> void:
	var w := _world([FLOOR])
	var p = await _grounded(w)
	p.apply_armor("defense")
	p.facing = 1
	await _frames(2)
	_check(p.shield_blocks(p.position.x + 30.0) and not p.shield_blocks(p.position.x - 30.0),
			"Defense armor: the shield blocks shots from the front only")
	var hp0: int = p.hp
	p.take_damage(4, p.position.x + 10.0)
	_check(p.hp == hp0 - 2 and p.state == Player.State.NORMAL, "Defense armor: half damage and no knockback")
	await _free(w)


func test_brave_saber() -> void:
	var w := _world([FLOOR])
	var p = await _grounded(w)
	p.apply_armor("brave")
	await _frames(2)
	p.in_shoot = true
	await _frames(3)
	p.in_shoot = false
	_check(p.attack != null and p.attack.ix_mode and p.attack.swing != 0 and _count_shots(0) == 0,
			"Brave armor: the attack button swings the beam saber instead of shooting")
	await _frames(40)
	p.apply_armor(N)
	_check(p.attack == null, "taking the Brave armor off puts the buster back")
	await _free(w)


func test_rapid_and_rifle() -> void:
	var w := _world([FLOOR])
	var p = await _grounded(w)
	p.apply_armor("boost")
	p.in_shoot = true
	await _frames(30)
	var rounds := _count_shots(0)
	p.in_shoot = false
	_check(rounds >= 4, "Boost armor: holding the button streams rapid shots (%d on screen)" % rounds)
	await _frames(60)
	p.apply_armor("ranger")
	p.in_shoot = true
	await _frames(85)
	p.in_shoot = false
	await _frames(2)
	var beam := false
	for s in get_nodes_in_group("player_shot"):
		if s is PlayerShot and s.rifle == 2 and s.pierce_all and absf(s.velocity.x) > 1000.0:
			beam = true
	_check(beam, "Ranger armor: full charge fires a piercing sniper beam")
	await _free(w)


func test_breaker() -> void:
	var results := {}
	for armor in [N, "brave", "defense"]:
		var w := _world([FLOOR])
		var wall = Breakable.new()
		wall.rect = Rect2(60, 68, 16, 32)
		w.add_child(wall)
		var p = await _grounded(w)
		p.apply_armor(armor)
		await _frames(2)
		p.in_shoot = true
		await _frames(85)
		p.in_shoot = false
		await _frames(30)
		results[armor] = not is_instance_valid(wall) or wall.is_queued_for_deletion()
		await _free(w)
	_check(not results[N] and results["brave"] and results["defense"],
			"cracked walls: basic charge no, Brave crescent / Defense charge yes (%s)" % str(results))


func test_boost_drive() -> void:
	var w := _world([FLOOR])
	var p = await _grounded(w)
	p.apply_armor("boost")
	p.set_core(100.0)
	var x0: float = p.position.x
	p.in_special = true
	await _frames(2)
	p.in_special = false
	_check(p.state == Player.State.SPECIAL and p.special_kind == "drive", "Boost armor: BOOST DRIVE starts at full core")
	await _frames(40)
	_check(p.position.x - x0 > 180.0 and p.core < 5.0,
			"BOOST DRIVE travels %.0f px and spends the core" % (p.position.x - x0))
	await _free(w)


func test_brave_dive() -> void:
	var w := _world([FLOOR])
	var p = await _grounded(w)
	p.apply_armor("brave")
	p.set_core(100.0)
	p.in_special = true
	await _frames(2)
	p.in_special = false
	var waves := 0
	for i in 90:
		await physics_frame
		waves = 0
		for c in w.get_children():
			if c.get_script() == Shockwave:
				waves += 1
		if waves > 0:
			break
	_check(waves == 2, "Brave armor: BRAVE DIVE drops and sends 2 shockwaves")
	await _free(w)


func test_barrier() -> void:
	var w := _world([FLOOR])
	var p = await _grounded(w)
	p.apply_armor("defense")
	p.set_core(100.0)
	p.in_special = true
	await _frames(2)
	p.in_special = false
	var hp0: int = p.hp
	p.take_damage(6, p.position.x - 10.0)
	_check(p.barrier_timer > 2.0 and p.hp == hp0 and p.core < 5.0 and p.state == Player.State.NORMAL,
			"Defense armor: HEX BARRIER blocks damage while IX keeps moving")
	await _frames(160)
	_check(p.barrier_timer <= 0.0, "the barrier wears off")
	await _free(w)


func test_snipe() -> void:
	var w := _world([FLOOR])
	var p = await _grounded(w)
	p.apply_armor("ranger")
	p.set_core(100.0)
	p.in_special = true
	await _frames(2)
	p.in_special = false
	var snipe := false
	for s in get_nodes_in_group("player_shot"):
		if s is PlayerShot and s.rifle == 3 and s.damage >= 10:
			snipe = true
	_check(snipe and p.core < 5.0, "Ranger armor: LOCK-ON SNIPE fires one huge beam")
	await _free(w)


# --- armor move effects (roadmap 11) ---------------------------------------------------

func _shot_families() -> Array:
	var out := []
	for s in get_nodes_in_group("player_shot"):
		if s is PlayerShot and not s.is_queued_for_deletion() and s.level > 0:
			out.append(s.family)
	return out


func test_armor_shot_looks() -> void:
	var w := _world([FLOOR])
	var p = await _grounded(w)
	var seen := {}
	for fam in [N, "brave", "defense", "ranger", "ultimate"]:
		p.apply_armor(fam)
		p.in_shoot = true
		await _frames(85)
		p.in_shoot = false
		await _frames(2)
		seen[fam] = _shot_families()
		await _frames(95)
	p.apply_armor(N)
	_check(seen[N] == [N] and seen["brave"] == ["brave"] and seen["defense"] == ["defense"]
			and seen["ranger"] == ["ranger"] and seen["ultimate"] == ["ultimate"],
			"charged shots carry the armor's look (%s)" % str(seen))
	# The armored shot sprites are real pixel art, not empty images.
	var claw: Image = PlayerShot._claw_image(false, ArmorFx.energy("brave"), ArmorFx.accent("brave"), 0)
	var lance: Image = PlayerShot._lance_image(2, 0.26, ArmorFx.energy("ranger"), ArmorFx.GOLD, 0)
	_check(_opaque(claw) > 60 and _opaque(lance) > 40,
			"Brave crescent / Ranger lance sprites drawn (%d / %d px)" % [_opaque(claw), _opaque(lance)])
	await _free(w)


func _opaque(img: Image) -> int:
	var n := 0
	for y in img.get_height():
		for x in img.get_width():
			if img.get_pixel(x, y).a > 0.0:
				n += 1
	return n


func _ghosts(w: Node) -> Array:
	var out := []
	for c in w.get_children():
		if c.get_script() == Afterimage and not c.is_queued_for_deletion():
			out.append(c)
	return out


func test_afterimages() -> void:
	var w := _world([FLOOR])
	var p = await _grounded(w)
	p.in_dash = true
	await _frames(12)
	p.in_dash = false
	_check(_ghosts(w).is_empty(), "neutral dash leaves no afterimages")
	await _frames(30)
	p.apply_armor("boost")
	p.set_core(100.0)
	p.in_special = true
	await _frames(2)
	p.in_special = false
	await _frames(14)
	var ghosts := _ghosts(w)
	var behind := true
	for g in ghosts:
		behind = behind and g.get_index() < p.get_index() and g.get_child_count() > 0
	_check(ghosts.size() >= 2 and behind, "BOOST DRIVE leaves afterimages behind IX (%d)" % ghosts.size())
	# A ghost is the whole figure (every part showing when it was made), composed and
	# faded as one image.
	var whole := not ghosts.is_empty()
	var fewest := 99
	for g in ghosts:
		fewest = mini(fewest, g.get_child_count())
		whole = whole and g is CanvasGroup and g.material is ShaderMaterial and g.get_child_count() >= 10
		for c in g.get_children():
			whole = whole and c is Sprite2D and c.texture != null and c.material == Afterimage.part_material()
	_check(whole, "an afterimage copies every part of the rig into one composed image (%d parts at least)" % fewest)
	await _frames(60)
	_check(_ghosts(w).is_empty(), "afterimages fade and free themselves")
	await _free(w)


func test_armor_fx_strips() -> void:
	var missing := []
	for fam in ArmorData.ARMORS + ["vanguard", "aero"]:
		for lv in [1, 2]:
			for strip in [ArmorFx.charge_strip(fam, lv), ArmorFx.muzzle_strip(fam, lv)]:
				if not ResourceLoader.exists("res://art/fx/%s.png" % strip) or not SpriteFx.FRAMES.has(strip):
					missing.append(strip)
	if not ResourceLoader.exists("res://art/fx/muzzle_echo.png") or not SpriteFx.FRAMES.has("muzzle_echo"):
		missing.append("muzzle_echo")
	_check(missing.is_empty(), "every armor / ECHO charge and muzzle strip is baked and registered %s" % str(missing))


func test_prism_stage() -> void:
	var lv = Level.new()
	lv.stage_id = "prism_gecko"
	root.add_child(lv)
	lv.load_from_file("res://levels/prism_gecko.txt")
	_check(lv.has_boss(), "Prism Gecko stage has a boss spawn")
	_check(lv.boss_arena.size == Vector2(22 * 16, 11 * 16),
			"boss arena detected (%s)" % str(lv.boss_arena.size))
	_check(lv.lasers.size() == 3, "3 laser emitters (%d)" % lv.lasers.size())
	var reflected := false
	for laser in lv.lasers:
		if laser.segments.size() == 2:
			reflected = true
	_check(reflected, "mirror bends a laser beam")
	_check(lv.breakables.size() == 1, "one cracked wall")
	var capsule := false
	for c in lv.entities():
		if c.get("part_id") == "brave_1":
			capsule = true
	_check(capsule, "Brave armor capsule 1/2 is in the Prism Gecko stage")
	lv.queue_free()
	await process_frame


func test_boss() -> void:
	var Gecko = load("res://scripts/enemies/prism_gecko.gd")
	var lv = Level.new()
	lv.stage_id = "prism_gecko"
	root.add_child(lv)
	lv.load_from_file("res://levels/prism_gecko.txt")
	var arena: Rect2 = lv.boss_arena
	var p = Player.new()
	p.scripted = true
	p.position = Vector2(arena.position.x + 60.0, arena.end.y - 1.0)
	lv.add_child(p)
	var b = Gecko.new()
	b.arena = arena
	b.position = lv.boss_spawn
	b.player = p
	lv.add_child(b)
	var seen := {}
	var inside := true
	var done := [false]
	b.defeated.connect(func() -> void: done[0] = true)
	for i in 900:
		await physics_frame
		p.invuln_timer = 1.0  # keep the player alive; we only watch the boss
		p.in_dir = 1 if (i / 90) % 2 == 0 else -1
		seen[b.state] = true
		if not arena.grow(1.0).has_point(b.position):
			inside = false
		if i == 420:
			b.take_damage(17)  # into phase 2
	_check(b.phase2, "boss enters phase 2 at half HP")
	_check(seen.size() >= 6, "boss cycles through its patterns (%d states seen)" % seen.size())
	_check(inside, "boss stays inside its arena")
	b._invuln = 0.0
	b.take_damage(99)
	for i in 150:
		await physics_frame
	_check(done[0] and not is_instance_valid(b), "boss death sequence emits defeated")
	lv.queue_free()
	await process_frame


# --- party / partner / weapon tests ------------------------------------------------

func test_party_swap() -> void:
	var w := _world([FLOOR])
	var p = await _grounded(w)
	p.setup_party(["ix", "sable"], 16)
	p.take_damage(5, p.position.x - 10.0)
	p.invuln_timer = 0.0
	await _frames(30)
	p.in_tag = true
	await _frames(2)
	p.in_tag = false
	_check(p.character == "sable" and p.hp == 16, "Tab swaps to the partner with its own HP")
	await _frames(2)
	p.in_tag = true
	await _frames(2)
	p.in_tag = false
	_check(p.character == "sable", "swap has a cooldown")
	await _frames(70)
	p.in_tag = true
	await _frames(2)
	p.in_tag = false
	_check(p.character == "ix" and p.hp == 11, "swapping back restores IX's HP (%d)" % p.hp)
	await _free(w)


## Every party member keeps its own visual; a benched one stays in the tree, hidden.
## Neither the benched visual nor one made during a tag may read the other member's
## attack module (SABLE's saber vs. ECHO's pistols: script errors on every frame).
func test_party_visuals() -> void:
	var w := _world([FLOOR])
	var p = await _grounded(w)
	p.setup_party(["sable", "echo"], 16)
	var seen := []
	for round in 4:
		# Attack (a swing / a shot aimed up) and tag while it is still going.
		p.in_shoot = true
		await physics_frame
		await process_frame
		p.in_shoot = false
		p.in_up = true
		for i in 3:
			await physics_frame
			await process_frame
		p.in_tag = true
		for i in 2:
			await physics_frame
			await process_frame
		p.in_tag = false
		p.in_up = false
		var own: bool = p.visual.visible and p.visual.character == p.character and p.visual._attack() == p.attack
		for id in p._visuals:
			var v = p._visuals[id]
			if v != p.visual:
				own = own and not v.visible and v._attack() == null
		seen.append([p.character, own])
		for i in 70:
			await physics_frame
			await process_frame
	_check(seen == [["echo", true], ["sable", true], ["echo", true], ["sable", true]],
			"SABLE + ECHO tags mid-attack: each visual reads only its own attack module (%s)" % str(seen))
	await _free(w)


func test_character_down() -> void:
	var w := _world([FLOOR])
	var p = await _grounded(w)
	p.setup_party(["ix", "echo"], 16)
	var died := [false]
	p.died.connect(func() -> void: died[0] = true)
	p.take_damage(99, p.position.x - 10.0)
	_check(p.character == "echo" and p.is_alive() and not died[0], "a downed character hands over to the partner")
	p.invuln_timer = 0.0
	p.take_damage(99, p.position.x - 10.0)
	_check(died[0] and not p.is_alive(), "the run fails only when both are down")
	await _free(w)


func test_tag_combo() -> void:
	var w := _world([FLOOR])
	var p = await _grounded(w)
	p.setup_party(["ix", "sable"], 16)
	p.register_hit()
	p.in_tag = true
	await _frames(2)
	p.in_tag = false
	_check(p.state == Player.State.SPECIAL and p.special_kind == "tag_strike",
			"swapping right after a hit starts a tag combo strike")
	await _free(w)


func test_saber_styles() -> void:
	var totals := []
	for style in 3:
		var w := _world([FLOOR])
		var p = await _grounded(w)
		p.setup_party(["sable"], 16)
		p.attack.style = style
		var foe = Walker.new()
		foe.max_hp = 99
		foe.speed = 0.0
		foe.position = Vector2(18, 100)
		w.add_child(foe)
		await _frames(3)
		await _saber_combo(p)
		totals.append(99 - foe.hp)
		await _free(w)
	_check(totals == [4, 7, 4], "saber 3-hit combo damage by style (flash, crush, counter) = %s" % str(totals))


## Every SABLE slash crescent (all swings, styles, both facings, the whole swing) is a
## polygon the renderer can triangulate, and grows with the swing.
func test_slash_crescents() -> void:
	var bad := []
	var drawn := 0
	for swing in SpriteVisual.SLASH:
		for style in 3:
			for f in [1, -1]:
				for i in 21:
					var arc := SpriteVisual.slash_arc(swing, style, SpriteVisual._swing_angle_at(swing, i / 20.0))
					if arc.is_empty():
						continue
					drawn += 1
					for w in [arc[3], arc[3] * 0.65, 2.0]:
						var pts := SpriteVisual.crescent_points(Vector2(4, -20), arc[0], arc[1], arc[2], w, f)
						if Geometry2D.triangulate_polygon(pts).is_empty():
							bad.append([swing, style, f, i])
	_check(bad.is_empty() and drawn > 200, "SABLE slash crescents triangulate (%d arcs, bad %s)" % [drawn, str(bad.slice(0, 3))])
	# The trail's leading edge is the blade's own angle (the saber turns continuously).
	var between: Array = SpriteVisual.slash_arc(1, 0, 0.3)
	_check(not between.is_empty() and is_equal_approx(between[1], 0.3),
			"the slash trail's leading edge follows the blade between sprite angles")
	var thin: Array = SpriteVisual.slash_arc(1, 0, SpriteVisual._swing_angle_at(1, 1.0))
	var heavy: Array = SpriteVisual.slash_arc(1, 1, SpriteVisual._swing_angle_at(1, 1.0))
	_check(heavy[3] > thin[3] * 1.5, "crush style slashes are heavier than flash (%.1f vs %.1f px)" % [heavy[3], thin[3]])


## A saber hit throws a spark in the sword style's colour.
func test_saber_sparks() -> void:
	var tints := []
	for style in 3:
		var w := _world([FLOOR])
		var p = await _grounded(w)
		p.setup_party(["sable"], 16)
		p.attack.style = style
		var foe = Walker.new()
		foe.max_hp = 99
		foe.speed = 0.0
		foe.position = Vector2(18, 100)
		w.add_child(foe)
		await _frames(3)
		p.in_shoot = true
		await _frames(1)
		p.in_shoot = false
		var found := false
		for i in 20:
			await physics_frame
			for c in w.get_children():
				if c is Explosion and c.tint.is_equal_approx(ArmorFx.saber(style)[1]):
					found = true
			if found:
				break
		tints.append(found)
		await _free(w)
	_check(tints == [true, true, true], "saber hits spark in the style colour (flash, crush, counter) %s" % str(tints))


func test_saber_crush_breaks_wall() -> void:
	var w := _world([FLOOR])
	var wall = Breakable.new()
	wall.rect = Rect2(14, 52, 16, 48)
	w.add_child(wall)
	var p = await _grounded(w)
	p.setup_party(["sable"], 16)
	p.attack.style = 1
	await _saber_combo(p)
	_check(not is_instance_valid(wall) or wall.is_queued_for_deletion(), "crush style 3rd slash breaks a cracked wall")
	await _free(w)


func test_parry() -> void:
	var w := _world([FLOOR])
	var p = await _grounded(w)
	p.setup_party(["sable"], 16)
	p.in_special = true
	await _frames(2)
	p.in_special = false
	p.take_damage(4, p.position.x + 10.0)
	_check(p.hp == 16 and p.attack.swing == 7, "parry blocks the hit and counters")
	await _free(w)


func test_echo_aim_and_hover() -> void:
	var w := _world([FLOOR])
	var p = await _grounded(w)
	p.setup_party(["echo"], 16)
	p.in_up = true
	p.in_shoot = true
	await _frames(20)
	p.in_shoot = false
	p.in_up = false
	var shots := get_nodes_in_group("echo_shot")
	_check(shots.size() >= 3 and shots[0].velocity.y < -300.0, "ECHO rapid-fires and aims straight up (%d shots)" % shots.size())
	await _frames(30)
	p.in_jump = true
	await _frames(30)
	p.in_jump = false
	await _frames(2)
	var y0: float = p.position.y
	p.in_jump = true
	await _frames(20)
	_check(absf(p.position.y - y0) < 1.0 and p.hovering, "ECHO hovers while jump is held in the air")
	await _free(w)


func test_echo_copy_mini() -> void:
	# A low ceiling 18 px above the floor between x = 60 and 140.
	var w := _world([FLOOR, Rect2(60, 50, 80, 32)])
	var p = await _grounded(w)
	p.setup_party(["echo"], 16)
	var foe = Walker.new()
	foe.max_hp = 2
	foe.drop_chance = 0.0
	foe.position = Vector2(40, 100)
	w.add_child(foe)
	await _frames(2)
	p.in_special = true
	await _frames(2)
	p.in_special = false
	await _frames(30)
	_check(p.attack.copy == "mini", "copy round copies a walker")
	p.in_special = true
	await _frames(2)
	p.in_special = false
	_check(p.mini, "special turns ECHO into the mini form")
	p.in_dir = 1
	await _frames(60)
	_check(p.position.x > 80.0, "mini form fits under an 18 px ceiling (x=%.0f)" % p.position.x)
	# The visual shows the crawler strip alone (no rig part of the standing figure).
	var vis = p.visual
	var parts_shown := 0
	for s in vis._parts:
		if s.visible:
			parts_shown += 1
	_check(vis.character == "echo" and vis._mini != null and vis._mini.visible and vis._mini.texture != null
			and parts_shown == 0, "ECHO's visual shows only the crawler in the mini form (%d parts showing)" % parts_shown)
	p.in_dir = 0
	p.in_special = true
	await _frames(2)
	p.in_special = false
	_check(p.mini, "cannot stand up under the low ceiling")
	await _free(w)


func test_weapons() -> void:
	var w := _world([FLOOR, Rect2(120, 40, 16, 60)])
	var p = await _grounded(w)
	p.weapons = ["buster"] + WeaponShot.ORDER
	# Refraction Beam bounces back from the wall.
	p.weapon_index = 1
	p.in_shoot = true
	await _frames(2)
	p.in_shoot = false
	await _frames(25)
	var beams := get_nodes_in_group("weapon_refraction_beam")
	_check(beams.size() == 1 and beams[0].velocity.x < 0.0, "Refraction Beam bounces off a wall")
	_check(p.weapon_energy["refraction_beam"] == WeaponShot.MAX_ENERGY - 1.0, "weapon energy is spent")
	await _frames(60)
	# Freeze Lance freezes a walker.
	var foe = Walker.new()
	foe.max_hp = 99
	foe.position = Vector2(60, 100)
	w.add_child(foe)
	p.weapon_index = 4
	p.in_shoot = true
	await _frames(2)
	p.in_shoot = false
	await _frames(15)
	_check(foe.frozen > 0.0, "Freeze Lance freezes an enemy")
	# Pulse Ring erases an enemy shot and hits the walker.
	var bullet = EnemyShot.new()
	bullet.position = p.position + Vector2(30, -14)
	w.add_child(bullet)
	var hp0: int = foe.hp
	p.weapon_index = 6
	p.in_shoot = true
	await _frames(2)
	p.in_shoot = false
	await _frames(25)
	_check(not is_instance_valid(bullet) and foe.hp < hp0, "Pulse Ring erases enemy shots and damages around IX")
	# Core Drill breaks a cracked wall.
	foe.queue_free()
	var wall = Breakable.new()
	wall.rect = Rect2(40, 68, 16, 32)
	w.add_child(wall)
	p.weapon_index = 5
	await _frames(70)
	p.in_shoot = true
	await _frames(2)
	p.in_shoot = false
	await _frames(25)
	_check(not is_instance_valid(wall) or wall.is_queued_for_deletion(), "Core Drill breaks a cracked wall")
	# Empty energy: no shot.
	p.weapon_energy["heat_mirage"] = 0.0
	p.weapon_index = 3
	p.in_shoot = true
	await _frames(2)
	p.in_shoot = false
	_check(get_nodes_in_group("weapon_heat_mirage").is_empty(), "no shot without weapon energy")
	await _free(w)


func test_boss_weakness() -> void:
	var Gecko = load("res://scripts/enemies/prism_gecko.gd")
	var w := _world([FLOOR])
	var b = Gecko.new()
	b.arena = Rect2(-200, 0, 400, 100)
	w.add_child(b)
	b.state = Gecko.S.RUN
	b.take_damage(2, "buster")
	b._invuln = 0.0
	var hp0: int = b.hp
	b.take_damage(3, "pulse_ring")
	_check(hp0 - b.hp == ceili(3 * Gecko.WEAK_MULT) and b.state == Gecko.S.DROP,
			"Pulse Ring is Prism Gecko's weakness (x%.1f, interrupts)" % Gecko.WEAK_MULT)
	b._invuln = 0.0
	b.state = Gecko.S.RUN
	b.take_damage(3, "pulse_ring")
	_check(b.state == Gecko.S.RUN, "weakness stagger has a cooldown (no stun lock)")
	await _free(w)


# --- stage gimmicks (phase 5 framework) ---------------------------------------------

const GIMMICK_MAP := """; @id gimmick_test
#..........................................................#
#..........................................................#
#..~~~~~...zzzzz...|||.....................................#
#..~~~~~...zzzzz...|||.....................................#
#..~~~~~...zzzzz...|||.....................................#
#..~~~~~...zzzzz...|||.....................................#
#..~~~~~...zzzzz...|||.....................................#
#..~~~~~...zzzzz...|||.......................b..d.......Y..#
#..........................................................#
#.....iiiiiiiiii..........cccc......mmmm..........eeee.....#
############################################################
"""


func test_gimmicks() -> void:
	var lv = Level.new()
	root.add_child(lv)
	lv.load_from_text(GIMMICK_MAP)
	var p = Player.new()
	p.scripted = true
	p.env = lv
	lv.add_child(p)
	# Water and low gravity cap the fall speed.
	for spot in [[Vector2(72, 40), 120.0, "water"], [Vector2(200, 40), 110.0, "low gravity"]]:
		p.position = spot[0]
		p.velocity = Vector2.ZERO
		await _frames(25)
		_check(p.velocity.y <= spot[1] + 0.5, "%s caps fall speed (vy=%.0f)" % [spot[2], p.velocity.y])
	# Lift pushes upward.
	p.position = Vector2(312, 120)
	p.velocity = Vector2.ZERO
	await _frames(20)
	_check(p.position.y < 90.0, "updraft lift pushes the player up (y=%.0f)" % p.position.y)
	# Ice keeps sliding after the input is released.
	p.position = Vector2(150, 143)
	p.velocity = Vector2.ZERO
	await _frames(40)
	p.in_dir = 1
	await _frames(40)
	p.in_dir = 0
	await _frames(4)
	_check(p.velocity.x > 40.0, "ice is slippery (vx=%.0f after release)" % p.velocity.x)
	await _frames(40)
	# Crumbling floor gives way.
	p.position = Vector2(440, 143)
	p.velocity = Vector2.ZERO
	await _frames(70)
	_check(p.position.y > 152.0, "crumbling floor drops the player onto the floor below (y=%.0f)" % p.position.y)
	# Moving platform moves.
	var mover = null
	for c in lv.entities():
		if c is AnimatableBody2D:
			mover = c
	var x0: float = mover.position.x
	await _frames(30)
	_check(absf(mover.position.x - x0) > 5.0, "moving platform slides")
	_check(lv.has_arena("hidden") and lv.arenas.hidden.rect.size.x > 0, "hidden boss room (b / d / Y) is detected")
	_check(lv.zone_at(Vector2(72, 60)) == "water" and lv.is_ice_at(Vector2(100, 150)), "zone / ice lookups")
	lv.queue_free()
	await process_frame


func test_ultimate() -> void:
	var w := _world([FLOOR])
	var p = await _grounded(w)
	p.apply_armor("ultimate")
	_check(p.stats.special == "nova" and p.stats.air_dashes == 1 and not p.stats.reveal and not p.stats.breaker,
			"Ultimate armor stats: nova, air dash, no exploration abilities")
	p.set_core(100.0)
	var x0: float = p.position.x
	p.in_special = true
	await _frames(2)
	p.in_special = false
	await _frames(45)
	_check(p.position.x - x0 > 200.0 and p.core < 15.0, "Nova Strike IX spends the core and travels %.0f px" % (p.position.x - x0))
	await _frames(20)
	p.in_shoot = true
	await _frames(85)
	p.in_shoot = false
	var found := false
	for i in 90:
		await physics_frame
		if not get_nodes_in_group("weapon_plasma").is_empty():
			found = true
			break
	_check(found, "Ultimate full charge leaves a plasma orb")
	await _free(w)
	var GameScript = load("res://scripts/autoload/game.gd")
	var g = GameScript.new()
	g.save_enabled = false
	g.new_game()
	_check(not g.set_armor("ultimate"), "ultimate armor locked before Eclipse")
	g.unlock_ultimate()
	_check(g.set_armor("ultimate") and g.is_ultimate() and g.stats.special == "nova", "ultimate armor after unlock")
	g.free()


## Every registered stage: structure checks, then a short smoke run of its bosses.
func test_all_stages() -> void:
	var weapons := ["refraction_beam", "gravity_wing", "heat_mirage", "freeze_lance", "core_drill", "pulse_ring"]
	for meta in Level.load_registry("res://levels"):
		var lv = Level.new()
		lv.stage_id = meta.id
		root.add_child(lv)
		lv.load_from_file(meta.path)
		var tag: String = meta.id
		var ok: bool = lv.spawn != Vector2.ZERO and lv.checkpoints.size() >= 1
		ok = ok and (lv.goal != null or lv.has_boss())
		if meta.has("boss"):
			ok = ok and lv.has_boss() and lv.boss_arena.size == Vector2(352, 176)
		if meta.has("weapon"):
			ok = ok and weapons.has(meta.weapon)
		if meta.has("hidden_boss"):
			ok = ok and lv.has_arena("hidden") and meta.has("hidden_id") and meta.has("hidden_require")
		_check(ok, "stage %s: spawn, checkpoint, rooms, metadata" % tag)
		for kind in ["main", "hidden"]:
			var key := "boss" if kind == "main" else "hidden_boss"
			if not meta.has(key) or not lv.has_arena(kind):
				continue
			var p = Player.new()
			p.scripted = true
			var arena: Rect2 = lv.arenas[kind].rect
			p.position = Vector2(arena.position.x + 40.0, arena.end.y - 1.0)
			lv.add_child(p)
			var b = load(meta[key]).new()
			b.arena = arena
			b.position = lv.arenas[kind].spawn
			b.player = p
			lv.add_child(b)
			var inside := true
			for i in 240:
				await physics_frame
				p.invuln_timer = 1.0
				if is_instance_valid(b) and not arena.grow(2.0).has_point(b.position):
					inside = false
			_check(is_instance_valid(b) and inside and b.get_max_hp() > 0,
					"stage %s %s boss runs 4 s inside its arena" % [tag, kind])
			if is_instance_valid(b):
				b.queue_free()
			p.queue_free()
			await physics_frame
		lv.queue_free()
		for s in get_nodes_in_group("enemy_shot"):
			s.queue_free()
		await process_frame


func test_stage_registry() -> void:
	var reg: Array = Level.load_registry("res://levels")
	var ids := reg.map(func(s): return s.id)
	_check(ids.size() >= 2 and ids[0] == "training" and ids.has("prism_gecko"),
			"stage registry reads levels/*.txt headers in order (%s)" % str(ids))
	var prism: Dictionary = reg[ids.find("prism_gecko")]
	_check(prism.get("boss", "") == "res://scripts/enemies/prism_gecko.gd" and prism.get("weapon") == "refraction_beam",
			"stage metadata: boss script and weapon")


func test_save_roundtrip() -> void:
	var GameScript = load("res://scripts/autoload/game.gd")
	var path := "user://test_save.json"
	var g = GameScript.new()
	g.save_path = path
	g.new_game()
	_check(not g.set_armor("ranger"), "cannot wear a locked armor")
	g.unlock("ranger_1")
	_check(not g.set_armor("ranger"), "one capsule half is not enough")
	g.unlock("ranger_2")
	_check(g.set_armor("ranger"), "both halves unlock the armor")
	g.collect("prism_gecko_hp_130_16")
	g.add_hp_bonus(2)
	g.mark_cleared("training")
	g.unlock_weapon("refraction_beam")
	_check(not g.set_party(["ix", "ix"]) and g.set_party(["sable", "echo"]), "party validation")
	g.save_game()
	var g2 = GameScript.new()
	g2.save_path = path
	g2.new_game()
	_check(g2.load_game(), "save file loads")
	_check(g2.armor() == "ranger" and g2.loadout() == _lo("ranger", "ranger", "ranger", "ranger"), "worn armor restored")
	_check(g2.max_hp() == 18 and g2.is_cleared("training") and g2.is_collected("prism_gecko_hp_130_16"),
			"progress restored (HP, clears, pickups)")
	_check(g2.stats.reveal and g2.stats.weapon == "rifle", "stats recomputed from the loaded armor")
	_check(g2.weapons_available() == ["buster", "refraction_beam"] and g2.party() == ["sable", "echo"],
			"weapons and party restored")
	# A save from the old part system: parts become armor halves, the Ultimate frame stays worn.
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify({"unlocked": ["vanguard_head", "vanguard_arm", "aero_leg"], "ultimate": true,
			"frame": "ultimate", "loadout": {"head": "vanguard", "body": "neutral", "arm": "vanguard", "leg": "aero"}}))
	f = null
	var g4 = GameScript.new()
	g4.save_path = path
	g4.new_game()
	_check(g4.load_game() and g4.is_armor_unlocked("brave") and not g4.is_armor_unlocked("ranger")
			and g4.is_unlocked("ranger_2") and g4.armor() == "ultimate",
			"old part saves migrate to armor halves (%s, %s)" % [str(g4.data.unlocked), g4.armor()])
	f = FileAccess.open(path, FileAccess.WRITE)
	f.store_string("{ not json")
	f = null
	var g3 = GameScript.new()
	g3.save_path = path
	g3.new_game()
	_check(not g3.load_game() and g3.armor() == N, "broken save file is rejected safely")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	g.free()
	g2.free()
	g3.free()
	g4.free()


# --- tests ---------------------------------------------------------------------

func test_landing() -> void:
	var w := _world([FLOOR])
	var p = _player(w, Vector2(0, 40))
	await _frames(60)
	_check(p.is_on_floor() and absf(p.position.y - 100.0) < 1.0,
			"falls and lands on the floor (y=%.2f)" % p.position.y)
	await _free(w)


func test_walk_speed() -> void:
	var w := _world([FLOOR])
	var p = await _grounded(w)
	var x0: float = p.position.x
	p.in_dir = 1
	await _frames(30)
	var dx: float = p.position.x - x0
	_check(absf(dx - 45.0) <= 2.0, "walk: 30 frames -> %.1f px (expect ~45)" % dx)
	await _free(w)


func test_jump_height() -> void:
	var w := _world([FLOOR])
	var p = await _grounded(w)
	var rise: float = await _max_rise(p, 70, 999)
	_check(rise > 55.0 and rise < 66.0, "full jump height %.1f px (expect ~63)" % rise)
	await _free(w)


func test_jump_cut() -> void:
	var w := _world([FLOOR])
	var p = await _grounded(w)
	var rise: float = await _max_rise(p, 70, 4)
	_check(rise > 15.0 and rise < 30.0, "tap jump height %.1f px (variable jump)" % rise)
	await _free(w)


func test_dash_distance() -> void:
	var w := _world([FLOOR])
	var p = await _grounded(w)
	var x0: float = p.position.x
	p.in_dash = true
	await _frames(40)
	var dx: float = p.position.x - x0
	_check(dx > 70.0 and dx < 82.0, "dash distance %.1f px (expect ~77)" % dx)
	_check(p.state != Player.State.DASH, "dash ends on its own while the button is held")
	await _free(w)


func test_dash_jump_reach() -> void:
	var w := _world([FLOOR])
	var p = await _grounded(w)
	p.in_dir = 1
	await _frames(10)
	var x0: float = p.position.x
	p.in_jump = true
	await _frames(3)
	await _wait_land(p)
	var normal: float = p.position.x - x0
	p.in_jump = false
	p.in_dir = 0
	await _frames(5)

	x0 = p.position.x
	p.in_dir = 1
	p.in_dash = true
	p.in_jump = true
	await _frames(3)
	await _wait_land(p)
	var dashed: float = p.position.x - x0
	_check(dashed > normal * 1.8,
			"dash jump reach %.0f px vs running jump %.0f px" % [dashed, normal])
	_check(normal < 7 * 16, "running jump cannot clear the 7-tile spike gap (%.0f px)" % normal)
	_check(dashed > 7 * 16 + 12, "dash jump clears the 7-tile spike gap (%.0f px)" % dashed)
	await _free(w)


func test_wall_slide() -> void:
	var w := _world([FLOOR, Rect2(40, -400, 32, 500)])
	var p = _player(w, Vector2(20, -150))
	p.in_dir = 1
	await _frames(60)
	_check(p.state == Player.State.WALL_SLIDE, "wall slide when holding toward a wall")
	_check(p.velocity.y <= p.wall_slide_speed + 0.01, "slide speed capped (%.1f)" % p.velocity.y)
	await _free(w)


func test_single_wall_climb() -> void:
	var w := _world([FLOOR, Rect2(40, -600, 32, 700)])
	var p = await _grounded(w, 33.0)
	var y0: float = p.position.y
	var top := y0
	p.in_dir = 1
	var hold := 0
	for i in 300:
		await physics_frame
		top = minf(top, p.position.y)
		if hold > 0:
			hold -= 1
			if hold == 0:
				p.in_jump = false
		elif p.wall_dir != 0 or p.is_on_floor():
			p.in_jump = true
			hold = 10
	var rise := y0 - top
	_check(rise > 180.0, "climbs a single wall with repeated wall kicks (+%.0f px)" % rise)
	await _free(w)


func test_buster_limit() -> void:
	var w := _world([FLOOR])
	var p = await _grounded(w)
	for i in 5:
		p.in_shoot = true
		await _frames(1)
		p.in_shoot = false
		await _frames(1)
	var n := _count_shots(0)
	_check(n == 3, "at most 3 tap shots on screen (got %d)" % n)
	await _free(w)


func test_charge_levels() -> void:
	var w := _world([FLOOR])
	var p = await _grounded(w)
	p.in_shoot = true
	await _frames(40)
	p.in_shoot = false
	await _frames(2)
	_check(_count_shots(1) == 1, "0.67 s hold -> mid charge shot")
	p.in_shoot = true
	await _frames(90)
	_check(p.charge_level() == 2, "1.5 s hold -> full charge ready")
	p.in_shoot = false
	await _frames(2)
	_check(_count_shots(2) == 1, "release -> full charge shot")
	await _free(w)


func test_iframes() -> void:
	var w := _world([FLOOR])
	var p = await _grounded(w)
	var hp0: int = p.hp
	p.take_damage(2, p.position.x - 10.0)
	p.take_damage(2, p.position.x - 10.0)
	_check(p.hp == hp0 - 2, "invulnerable right after a hit")
	await _frames(int(p.invuln_time * 60.0) + 2)
	p.take_damage(2, p.position.x - 10.0)
	_check(p.hp == hp0 - 4, "takes damage again after i-frames")
	await _free(w)


func test_level_file() -> void:
	var lv = Level.new()
	root.add_child(lv)
	lv.load_from_file("res://levels/test_stage.txt")
	_check(lv.width >= 100 and lv.height >= 15, "stage loads (%dx%d tiles)" % [lv.width, lv.height])
	_check(lv.spawn != Vector2.ZERO, "stage has a spawn point")
	_check(lv.goal != null, "stage has a goal")
	_check(lv.checkpoints.size() >= 1, "stage has checkpoints (%d)" % lv.checkpoints.size())
	var area := 0
	for r in lv.solid_rects:
		area += r.size.x * r.size.y
	var tiles := 0
	for y in lv.height:
		for x in lv.width:
			if lv.is_solid(x, y):
				tiles += 1
	_check(area == tiles, "merged collision covers every solid tile (%d tiles -> %d rects)"
			% [tiles, lv.solid_rects.size()])
	lv.queue_free()
	await process_frame


# --- whole-body attack motions (phase 17) ---------------------------------------------------

## A stand-in player for the visual: every field sprite_visual.gd reads, settable.
class Puppet:
	extends RefCounted
	var character := "ix"
	var attack = null
	var invuln_timer := 0.0
	var anim_time := 0.0
	var shoot_pose_timer := 0.0
	var velocity := Vector2.ZERO
	var air_dashing := false
	var flying := false
	var gliding := false
	var crouching := false
	var mini := false
	var special_kind := ""
	var special_phase := 0
	var facing := 1
	## visual_facing() when not 0 (a flinch turned to the blow).
	var face := 0
	var on_floor := true
	var dashing := false
	var wall := false
	var charge := 0
	## hurt_anim() while hurt ("" = not hurt).
	var hurt := ""
	var hit_flash := 0.0
	var hit_blink := false
	## A party player's active visual (null: whichever visual reads this is active).
	var visual = null

	func visual_facing() -> int:
		return face if face != 0 else facing

	func is_on_floor() -> bool:
		return on_floor

	func is_dashing() -> bool:
		return dashing

	func is_wall_sliding() -> bool:
		return wall

	func is_hurt() -> bool:
		return hurt != ""

	func charge_level() -> int:
		return charge

	func hurt_anim() -> String:
		return hurt


## A saber attack's fields as the visual reads them.
class Blade:
	extends RefCounted
	var swing := 0
	var swing_t := 0.0
	var swing_len := 0.3
	var style := 0
	var low := false
	var parry_t := 0.0
	var ix_mode := false


## ECHO's pistols as the visual reads them.
class Guns:
	extends RefCounted
	var dir := Vector2(1, 0)
	var form := ""
	var copy := ""
	var hand := 0

	func aim() -> Vector2:
		return dir


## What echo_attack.gd muzzle() asks of its player.
class Gunner:
	extends RefCounted
	var visual

	func visual_facing() -> int:
		return 1


## A visual driven by hand (no _process of its own): step it with _vstep().
func _puppet_visual(id: String, pup, armor := "neutral"):
	pup.character = id
	var v = SpriteVisual.new()
	v.player = pup
	v.character = id
	if id == "ix":
		v.part_armor = ArmorData.set_loadout(armor)
	root.add_child(v)
	v.set_process(false)
	return v


func _vstep(v, n := 1) -> void:
	for i in n:
		v.player.anim_time += 1.0 / 60.0
		v.player.shoot_pose_timer = maxf(v.player.shoot_pose_timer - 1.0 / 60.0, 0.0)
		v._process(1.0 / 60.0)


static func _v2(a: Array) -> Vector2:
	return Vector2(a[0], a[1])


## Shooting stances: every animation a shot can leave in has a "<base>_shoot" stance on
## the same clock; the shots still leave within 2 units of where they left before (the
## base frame's muzzle / shoulder), ECHO's far pistol included; the game swaps the
## stance in while shooting or charging and keeps the step.
func test_shoot_stances() -> void:
	var anims_gd = load("res://tools/sprites/anims.gd")
	var bases: Array = anims_gd.SHOOT_BASES
	var missing := []
	for id in ["ix", "sable", "echo"]:
		var anims: Dictionary = SpriteVisual.rig(id).anims
		for b in bases:
			var s = anims.get(b + SpriteVisual.SHOOT)
			if s == null or s.frames.size() != anims[b].frames.size() or s.fps != anims[b].fps or s.loop != anims[b].loop:
				missing.append("%s/%s" % [id, b])
	_check(missing.is_empty() and bases.size() == 16,
			"every animation a shot can leave in has a shooting stance on the same clock (missing %s)" % str(missing))
	# Muzzle (IX's buster) and near shoulder (the pistol / sword pivot) per stance frame
	# against the frame it is built on.
	var worst := 0.0
	var where := ""
	for id in ["ix", "sable", "echo"]:
		var rig: Dictionary = SpriteVisual.rig(id)
		for v in rig.variants:
			var e: Dictionary = rig.rigs[v]
			for b in bases:
				if not rig.anims.has(b + SpriteVisual.SHOOT):
					continue
				var sf: Array = rig.anims[b + SpriteVisual.SHOOT].frames
				var bf: Array = rig.anims[b].frames
				for i in sf.size():
					for key in ["muzzle", "shoulder"]:
						var d := _v2(e[key][int(sf[i])]).distance_to(_v2(e[key][int(bf[i])]))
						if d > worst:
							worst = d
							where = "%s/%s %s %s[%d]" % [id, v, key, b, i]
	_check(worst < 2.0, "the shooting stances move the shot anchors less than 2 units (worst %.2f, %s)" % [worst, where])
	# ...and never back: a stance leans into the shot, it does not straighten a leaning
	# body (a crouched or dashing shot still reaches what it reached before).
	var back := 0.0
	var back_at := ""
	for id in ["ix", "sable", "echo"]:
		var rig: Dictionary = SpriteVisual.rig(id)
		for v in rig.variants:
			var e: Dictionary = rig.rigs[v]
			for b in bases:
				if not rig.anims.has(b + SpriteVisual.SHOOT):
					continue
				var sf: Array = rig.anims[b + SpriteVisual.SHOOT].frames
				var bf: Array = rig.anims[b].frames
				for i in sf.size():
					var d: float = float(e.muzzle[int(bf[i])][0]) - float(e.muzzle[int(sf[i])][0])
					if d > back:
						back = d
						back_at = "%s/%s %s[%d]" % [id, v, b, i]
	_check(back <= 0.25, "no shooting stance moves the muzzle back from its base frame's (worst %.2f %s)" % [back, back_at])
	# ECHO: every aim from the near pistol, and level shots from the far one (spawn as
	# echo_attack.gd places it), against the near barrel of the base frame.
	var vis = SpriteVisual.new()
	vis.player = PreviewPuppet.new()
	vis.character = "echo"
	root.add_child(vis)
	vis.set_process(false)
	await process_frame
	var gunner := Gunner.new()
	gunner.visual = vis
	var atk = load("res://scripts/player/echo_attack.gd").new(gunner)
	var rig: Dictionary = SpriteVisual.rig("echo")
	var aims := [Vector2(1, 0), Vector2(1, -1).normalized(), Vector2(0, -1), Vector2(1, 1).normalized(), Vector2(0, 1)]
	var worst_near := 0.0
	var worst_far := 0.0
	var far_ahead := [INF, -INF]
	var far_spawn := 0.0
	for b in bases:
		if not rig.anims.has(b + SpriteVisual.SHOOT):
			continue
		var sf: Array = rig.anims[b + SpriteVisual.SHOOT].frames
		var bf: Array = rig.anims[b].frames
		for i in sf.size():
			for aim in aims:
				vis.frame = int(bf[i])
				# The old line: the base frame's shoulder and the arm's tip turned to the aim
				# (aiming straight up, pistol_tip() now raises the arm beside the head).
				var old: Vector2 = vis.shoulder_right() + _v2(rig.rigs[rig.variants[0]].arm.tip).rotated(aim.angle())
				vis.frame = int(sf[i])
				worst_near = maxf(worst_near, atk.muzzle(aim).distance_to(old))
				if aim.y == 0.0:
					var spawn: Vector2 = atk.muzzle(aim, true)
					var barrel: Vector2 = vis.pistol_tip(aim, true)
					worst_far = maxf(worst_far, spawn.distance_to(old))
					var ahead: float = barrel.x - vis.pistol_tip(aim).x
					far_ahead = [minf(far_ahead[0], ahead), maxf(far_ahead[1], ahead)]
					far_spawn = maxf(far_spawn, spawn.distance_to(barrel))
	vis.queue_free()
	# The far pistol as drawn ends where pistol_tip(far) puts its barrel end (its flash).
	var pup := Puppet.new()
	pup.attack = Guns.new()
	pup.shoot_pose_timer = 0.3
	var shooter = _puppet_visual("echo", pup)
	_vstep(shooter)
	shooter._kick_t = 99.0
	_vstep(shooter)
	var fa: Dictionary = shooter._cur.get("far_arm", {})
	var drawn := Vector2(INF, INF)
	for fp in shooter._far_parts:
		if fp[1] == "elbow":
			var s: Sprite2D = shooter._parts[fp[0]]
			var reach: float = (_v2(fa.tip) - Vector2.RIGHT.rotated(float(fa.drop)) * float(fa.upper)).length()
			drawn = s.position / shooter._texels + Vector2.RIGHT.rotated(s.rotation + float(fp[2])) * reach
	var far_drawn_off: float = drawn.distance_to(shooter.pistol_tip(Vector2(1, 0), true))
	shooter.queue_free()
	_check(far_drawn_off < 0.05, "ECHO's far pistol is drawn with its barrel ending at pistol_tip(far), where its flash goes (%.3f)" % far_drawn_off)
	_check(worst_near < 2.0 and worst_far < 2.0,
			"ECHO's shots leave within 2 units of the old line, near pistol (%.2f) and far pistol (%.2f)" % [worst_near, worst_far])
	# Its shots leave the far pistol's muzzle (they used to leave some 5 units behind it:
	# the barrel reached far past the near one, the shots may not), which ends just past
	# the near pistol's.
	_check(far_spawn < 0.3 and far_ahead[0] >= 0.5 and far_ahead[1] <= 2.0,
			"ECHO's far-pistol shots leave its drawn muzzle (within %.2f), which ends %.1f..%.1f units past the near pistol's"
			% [far_spawn, far_ahead[0], far_ahead[1]])
	# In the game: IX shooting swaps the stance in on the base's step and back out.
	var w := _world([FLOOR])
	var p = await _grounded(w)
	p.in_dir = 1
	await _frames(14)
	var run_i: int = p.visual.frame
	var run_anim: String = p.visual.anim
	p.in_shoot = true
	await _frames(1)
	p.in_shoot = false
	await process_frame
	var shoot_anim: String = p.visual.anim
	var sf: Array = SpriteVisual.rig("ix").anims.get("run_shoot", {"frames": []}).frames
	var rf: Array = SpriteVisual.rig("ix").anims.run.frames
	var step := absi(sf.find(p.visual.frame) - rf.find(run_i))
	var phase_kept: bool = mini(step, rf.size() - step) <= 1
	p.in_dir = 0
	await _frames(40)
	_check(run_anim == "run" and shoot_anim == "run_shoot" and phase_kept and p.visual.anim == "idle",
			"IX shooting on the run: %s -> %s on the same step, back to %s" % [run_anim, shoot_anim, p.visual.anim])
	# A held charge keeps the braced stance from the press (the tap's shot timer runs out
	# before the first charge level) to the release, its far hand on the buster's wrist.
	p.in_shoot = true
	var dropped := []
	for f in 40:
		await physics_frame
		await process_frame
		if f >= 1 and not p.visual.anim.ends_with(SpriteVisual.SHOOT):
			dropped.append("%d:%s" % [f, p.visual.anim])
	_check(dropped.is_empty(), "the braced stance holds every frame from the press while charging (dropped %s)" % str(dropped.slice(0, 4)))
	var held: String = p.visual.anim
	var grip = p.visual._cur.get("far_arm")
	var hand := Vector2(INF, INF)
	var want := Vector2.ZERO
	if grip != null:
		want = p.visual._drawn.shoulder + _v2(grip.grip)
	for fp in p.visual._far_parts if grip != null else []:
		if fp[1] == "elbow":
			var s: Sprite2D = p.visual._parts[fp[0]]
			hand = s.position / p.visual._texels + Vector2.RIGHT.rotated(s.rotation + float(fp[2])) * float(grip.fore)
	p.in_shoot = false
	await _frames(30)
	_check(held == "idle_shoot" and hand.distance_to(want) < 0.6,
			"charging holds the stance with the far hand on the buster (%s, hand %.2f from the grip)" % [held, hand.distance_to(want)])
	await _free(w)
	# ECHO firing level: the pistols take turns, each shot on the near pistol's line.
	w = _world([FLOOR])
	p = await _grounded(w)
	p.setup_party(["echo"], 16)
	await _frames(3)
	p.in_shoot = true
	var hands := []
	var off_line := 0.0
	var seen := {}
	for f in 40:
		await physics_frame
		for s in get_nodes_in_group("echo_shot"):
			if not seen.has(s):
				seen[s] = true
				hands.append(p.attack.hand)
				off_line = maxf(off_line, absf(s.position.y - (p.position.y + p.attack.muzzle(Vector2(1, 0)).y)))
	p.in_shoot = false
	var alternating := hands.size() >= 4
	for i in range(1, hands.size()):
		alternating = alternating and hands[i] != hands[i - 1]
	_check(alternating and hands[0] == 0 and off_line < 2.0,
			"ECHO's pistols take turns aiming level (%s), every shot within 2 units of the line (%.2f)" % [str(hands), off_line])
	await _free(w)


## Slashes (SABLE, Brave IX): each swing plays its own whole-body animation by swing
## progress, the blade eases through anticipation and strike, the trail stays on the
## blade, the crouch slash sweeps round flat and Brave IX's arm follows the swing.
func test_slash_motions() -> void:
	var want := {1: "slash1", 2: "slash2", 3: "slash3", 4: "slash_air", 5: "slash_dash", 6: "slash_wall", 7: "slash3"}
	var bad := []
	var off_blade := 0.0
	for swing in want:
		var pup := Puppet.new()
		var blade := Blade.new()
		blade.swing = swing
		pup.attack = blade
		pup.on_floor = swing != 4
		pup.dashing = swing == 5
		pup.wall = swing == 6
		var v = _puppet_visual("sable", pup)
		var frames: Array = SpriteVisual.rig("sable").anims[want[swing]].frames
		var shown := []
		for i in 30:
			blade.swing_t = (i + 0.5) / 30.0 * blade.swing_len
			_vstep(v)
			if v.anim != want[swing]:
				bad.append([swing, v.anim])
				break
			if shown.is_empty() or shown[-1] != v.frame:
				shown.append(v.frame)
			# The blade turns about the frame's shoulder (the trail's centre is that shoulder
			# moved onto the blade's line, its leading edge the blade).
			var tip: Vector2 = v.shoulder_right() + v._tip_at.rotated(v._arm_angle) + Vector2(v._reach, 0).rotated(v._arm_angle)
			off_blade = maxf(off_blade, v._drawn.tip.distance_to(tip))
		if shown.map(func(f) -> int: return int(f)) != frames.map(func(f) -> int: return int(f)):
			bad.append([swing, "frames", shown])
		v.queue_free()
	_check(bad.is_empty(), "every swing plays its own slash, frame by frame with the swing's progress (%s)" % str(bad.slice(0, 2)))
	_check(off_blade < 0.01, "the drawn blade turns about the slash frame's shoulder, the trail's centre on its line (%.3f)" % off_blade)
	# Anticipation, then the strike under way and trailing as the hitbox goes live
	# (saber_attack.gd 0.2..0.75), most of the arc swept inside the hit window. Counted
	# from where the blade is when hits begin (not from behind its start).
	var a0 := SpriteVisual._swing_angle_at(1, 0.0)
	var a1 := SpriteVisual._swing_angle_at(1, 1.0)
	var pulled := SpriteVisual._swing_angle_at(1, 0.05) < a0 \
			and SpriteVisual.slash_arc(1, 0, SpriteVisual._swing_angle_at(1, 0.05)).is_empty()
	var in_window := (SpriteVisual._swing_angle_at(1, 0.75) - maxf(a0, SpriteVisual._swing_angle_at(1, 0.2))) / (a1 - a0)
	var late := 0.0
	for swing in [1, 2, 3]:
		var dir := -1.0 if swing == 2 else 1.0
		var under_way: bool = (SpriteVisual._swing_angle_at(swing, 0.2) - SpriteVisual._swing_angle_at(swing, 0.0)) * dir > 0.3
		# Progress past 0.2 at which the trail shows (the hitbox is live from 0.2).
		var shows := 1.0
		for i in 100:
			var k := 0.2 + i * 0.002
			if not SpriteVisual.slash_arc(swing, 0, SpriteVisual._swing_angle_at(swing, k)).is_empty():
				shows = k
				break
		late = maxf(late, shows - 0.2 if under_way else 1.0)
	_check(pulled and in_window > 0.8 and late < 0.035,
			"a slash draws back first (no trail yet), is under way and trailing by %.3f into the hit window, and sweeps %.0f%% of its arc while it can hit"
			% [late, in_window * 100.0])
	# Crouch slash: kneeling, the blade swept flat from behind round to straight ahead.
	var pup := Puppet.new()
	var low := Blade.new()
	low.swing = 5
	low.low = true
	pup.attack = low
	pup.crouching = true
	var v = _puppet_visual("sable", pup)
	var sweeps := []
	var lows := {}
	for i in 12:
		low.swing_t = (i + 0.5) / 12.0 * low.swing_len
		_vstep(v)
		lows[v.anim] = true
		sweeps.append(v._sweep)
	var tip_y: float = v._drawn.tip.y
	v.queue_free()
	_check(lows.keys() == ["crouch_slash"] and sweeps[0] > PI * 0.55 and sweeps[-1] < 0.05 and tip_y > -6.0,
			"the crouch slash sweeps round flat from wound up behind (%.2f) to ahead (%.2f), ending along the floor (tip %.1f)"
			% [sweeps[0], sweeps[-1], tip_y])
	# Brave IX: the arm follows the blade's swing (it used to stay level).
	pup = Puppet.new()
	var brave := Blade.new()
	brave.swing = 1
	brave.ix_mode = true
	brave.style = 3
	brave.swing_t = 0.3 * brave.swing_len
	pup.attack = brave
	pup.shoot_pose_timer = 0.3
	v = _puppet_visual("ix", pup, "brave")
	_vstep(v)
	_check(v.anim == "slash1" and v._armed and is_equal_approx(v._arm_angle, SpriteVisual._swing_angle_at(1, brave.swing_t / brave.swing_len))
			and absf(v._arm_angle) > 0.3, "Brave IX's sword arm follows its swing (%s, %.2f rad)" % [v.anim, v._arm_angle])
	# ...and the slash trail's leading edge runs along the beam as drawn (the beam leaves
	# the fist, two units off the arm's line; the trail was drawn out from the shoulder
	# along the arm's angle, beside the beam).
	var edge_off := INF
	if v.has_method("trail_centre"):
		edge_off = 0.0
		for i in 12:
			brave.swing_t = (0.25 + i * 0.05) * brave.swing_len
			_vstep(v)
			var arc: Array = SpriteVisual.slash_arc(1, 2, v._arm_angle)
			if arc.is_empty():
				continue
			var c: Vector2 = v.trail_centre()
			var d1 := Vector2.RIGHT.rotated(float(arc[1]))
			for r in [float(arc[2]) - float(arc[3]), float(arc[2])]:
				edge_off = maxf(edge_off, _line_dist(c + d1 * r, v._drawn.fist, v._drawn.beam))
	v.queue_free()
	_check(edge_off < 0.1, "Brave IX's slash trail runs its leading edge along the beam as drawn (%.2f off)" % edge_off)
	# Dash slash: the thrust wedge lies on the blade as drawn, its base and tip on the line
	# from the drawn fist to the drawn point (SABLE's saber, Brave IX's beam).
	var wedge_off := 0.0
	var wedges := 0
	var dash_anims := {}
	for id in ["sable", "ix"]:
		pup = Puppet.new()
		var dash := Blade.new()
		dash.swing = 5
		dash.ix_mode = id == "ix"
		dash.style = 3 if id == "ix" else 0
		pup.attack = dash
		pup.dashing = true
		pup.shoot_pose_timer = 0.3 if id == "ix" else 0.0
		v = _puppet_visual(id, pup, "brave" if id == "ix" else "neutral")
		if v.has_method("thrust_wedge"):
			wedges += 1
			for i in 20:
				dash.swing_t = (i + 0.5) / 20.0 * dash.swing_len
				_vstep(v)
				dash_anims[v.anim] = true
				for q in v.thrust_wedge(dash.swing_t / dash.swing_len):
					wedge_off = maxf(wedge_off, _line_dist(q, v._drawn.fist, v._drawn.tip))
		v.queue_free()
	_check(wedges == 2 and dash_anims.keys() == ["slash_dash"] and wedge_off < 0.5,
			"the dash slash's thrust wedge lies on the blade as drawn (base and tip %.2f off its line)" % wedge_off)
	# The crouch slash draws what it hits (saber_attack.gd LOW_BOX, live from 0.2 to 0.75
	# of the swing): wound up by the time it goes live, its blade (Brave IX's beam) and its
	# trail in front of the body all through the hit window, never back past the box's
	# near end (they swept the floor behind the body), and its leading edge carried along
	# the floor out to the box's front edge (it stopped some 20 units short).
	var box_l: float = SaberAttack.LOW_BOX[1].x - SaberAttack.LOW_BOX[0].x * 0.5
	var box_r: float = SaberAttack.LOW_BOX[1].x + SaberAttack.LOW_BOX[0].x * 0.5
	var low_ok := true
	var low_seen := []
	for id in ["sable", "ix"]:
		pup = Puppet.new()
		var cut := Blade.new()
		cut.swing = 5
		cut.low = true
		cut.ix_mode = id == "ix"
		cut.style = 3 if id == "ix" else 0
		pup.attack = cut
		pup.crouching = true
		pup.shoot_pose_timer = 0.3 if id == "ix" else 0.0
		v = _puppet_visual(id, pup, "brave" if id == "ix" else "neutral")
		var wound := INF
		var blade_x := INF
		var xs := [INF, -INF]
		for i in 56:
			var k := 0.2 + i * 0.01
			cut.swing_t = k * cut.swing_len
			_vstep(v)
			if i == 0:
				wound = v._sweep
			blade_x = minf(blade_x, v._drawn.beam.x if id == "ix" else v._drawn.tip.x)
			if v.has_method("sweep_trail_shapes"):
				for shape in v.sweep_trail_shapes(k):
					for q in shape[1]:
						xs = [minf(xs[0], q.x), maxf(xs[1], q.x)]
		low_ok = low_ok and v.anim == "crouch_slash" and wound <= PI * 0.5 and blade_x >= box_l - 3.0 \
				and xs[0] >= box_l - 3.0 and xs[1] <= box_r + 3.0 and xs[1] >= box_r - 3.0
		low_seen.append("%s: swept to %.2f rad, blade from x %.1f, drawn x %.1f..%.1f" % [id, wound, blade_x, xs[0], xs[1]])
		v.queue_free()
	_check(low_ok, "the crouch slash is wound up as it goes live, its blade and trail drawn over the low box (x %.0f..%.0f) all through the hit window (%s)"
			% [box_l, box_r, "; ".join(low_seen)])
	await process_frame


## What the combat-feel round taught the visual (and the phase 17 integration fixed)
## stays: the hit poses as player.hurt_anim() names them, the flinch shown once and
## turned to the blow, no weapon arm in any hit pose, the after-hit blink, the crouch
## slash ending in the held crouch, a solid body before the first tint, and a benched
## visual that does not replay its old state when tagged back in.
func test_visual_contracts() -> void:
	var pup := Puppet.new()
	var guns := Guns.new()
	pup.attack = guns
	var v = _puppet_visual("echo", pup)
	_check(v.body_alpha() == 1.0, "a new visual's body is solid before its first tint")
	var picked := []
	var armless := true
	for h in SpriteVisual.NO_WEAPON_ARM.slice(3):
		pup.hurt = h
		_vstep(v, 2)
		picked.append(v.anim)
		armless = armless and not v._armed
	_check(picked == ["hurt", "knockback", "down", "down_wall", "getup"],
			"the hit poses are the ones player.hurt_anim() names (%s)" % str(picked))
	pup.hurt = ""
	_vstep(v, 2)
	var armed_again: bool = v._armed
	_check(armless and armed_again and SpriteVisual.NO_WEAPON_ARM == ["rush", "dive_rise", "dive", "hurt", "knockback",
			"down", "down_wall", "getup"], "no weapon arm in a rush, a dive or any hit pose (ECHO's pistol arm comes back after)")
	# The flinch: recoil frame, then the recovery frame held; turned to the blow.
	pup.hurt = "hurt"
	pup.face = -1
	var hurt_frames: Array = SpriteVisual.rig("echo").anims.hurt.frames
	var seq := []
	for i in 40:
		_vstep(v)
		seq.append(v.frame)
	var turned: bool = v._rig.scale.x < 0.0
	pup.hurt = ""
	pup.face = 0
	_vstep(v)
	_check(seq[0] == int(hurt_frames[0]) and seq[-1] == int(hurt_frames[1]) and seq.count(int(hurt_frames[0])) < 8
			and seq.slice(seq.find(int(hurt_frames[1]))).all(func(f) -> bool: return f == int(hurt_frames[1])),
			"the flinch plays once: recoil, then the recovery frame held")
	_check(turned and v._rig.scale.x > 0.0, "the flinch is drawn turned to the blow (visual_facing), then faces on")
	# The blink after a hit: 3 frames on, 3 off, once the white flash is over.
	pup.invuln_timer = 2.0
	pup.hit_blink = true
	var alphas := []
	for i in 12:
		await physics_frame
		_vstep(v)
		alphas.append(v.body_alpha())
	var flips := 0
	for i in range(1, alphas.size()):
		if alphas[i] != alphas[i - 1]:
			flips += 1
	_check(alphas.count(0.0) == 6 and alphas.count(1.0) == 6 and flips >= 3 and flips <= 4,
			"after a hit the body blinks 3 frames on, 3 off (%s)" % str(alphas))
	pup.invuln_timer = 0.0
	pup.hit_blink = false
	v.queue_free()
	# The crouch slash hands over to the held crouch frame, not the stand-to-crouch one.
	pup = Puppet.new()
	var blade := Blade.new()
	blade.swing = 5
	blade.low = true
	blade.swing_t = 0.25
	pup.attack = blade
	pup.crouching = true
	v = _puppet_visual("sable", pup)
	_vstep(v, 2)
	var during: String = v.anim
	blade.swing = 0
	blade.low = false
	_vstep(v)
	var held_crouch := int(SpriteVisual.rig("sable").anims.crouch.frames[-1])
	_check(during == "crouch_slash" and v.anim == "crouch" and v.frame == held_crouch,
			"a crouch slash ends straight in the held crouch frame (%s -> %s %d)" % [during, v.anim, v.frame])
	v.queue_free()
	# Tagged out in mid-air, tagged back in on the ground: no landing replayed; tagged
	# out during the warp-in: the warp does not play again.
	var w := _world([FLOOR])
	var p = await _grounded(w)
	p.setup_party(["ix", "sable"], 16)
	p.visual.force_anim = "warp_in"
	await _frames(2)
	p.in_jump = true
	await _frames(6)
	p.in_jump = false
	var ix_visual = p.visual
	p.in_tag = true
	await _frames(2)
	p.in_tag = false
	var tagged: bool = p.character == "sable"
	await _frames(90)
	p.in_tag = true
	await _frames(2)
	p.in_tag = false
	var after := []
	for i in 6:
		await physics_frame
		await process_frame
		after.append(p.visual.anim)
	_check(tagged and p.visual == ix_visual and not after.has("land") and ix_visual.force_anim == ""
			and ix_visual._rig.visible, "a visual tagged back in starts from the player's state now (%s)" % str(after))
	await _free(w)


## What follows an attack: the body recovers from a slash into the next pose instead of
## snapping (a hit pose cuts straight in), a slash the body cannot play where it is
## gives way to what the body does, effects and the dash brake follow the base
## animation under a stance or a dash slash, a tag never hands the partner's shot (its
## stance, kick or muzzle flash) or a stale clip to the one coming in, ECHO's raised
## arm stays off the face and Brave IX's beam stops at the floor.
func test_attack_followups() -> void:
	# Recovery: from the last slash frame into what follows, eased (no frame moves the
	# torso more than a part of the way), settling exactly on the new pose.
	var worst := ""
	for case in [[1, false, "idle"], [2, false, "idle"], [3, false, "idle"], [5, true, "crouch"]]:
		var pup := Puppet.new()
		var blade := Blade.new()
		blade.swing = case[0]
		blade.low = case[1]
		pup.crouching = case[1]
		pup.attack = blade
		var v = _puppet_visual("sable", pup)
		for i in 20:
			blade.swing_t = (i + 1) / 20.0 * blade.swing_len
			_vstep(v)
		var torso: Sprite2D = v._parts[v._torso_part]
		var path := [torso.position / v._texels]
		blade.swing = 0
		blade.low = false
		for i in 30:
			_vstep(v)
			path.append(torso.position / v._texels)
		var row: Array = v._cur.frames[v.frame][v._torso_part]
		var gap: float = (path[0] as Vector2).distance_to(path[-1])
		var step := 0.0
		for i in range(1, path.size()):
			step = maxf(step, (path[i] as Vector2).distance_to(path[i - 1]))
		var settled: bool = (path[-1] as Vector2).distance_to(Vector2(row[0], row[1])) < 0.01 and v.anim == case[2]
		if not (settled and gap > 1.0 and step < gap * 0.35):
			worst += " %s: gap %.1f, largest step %.1f, settled %s;" % [str(case), gap, step, settled]
		v.queue_free()
	_check(worst == "", "after a slash the body eases into what follows, the finisher out of its lunge too%s" % worst)
	# Chained combo cuts ease into each other; a hit cuts straight in.
	var pup := Puppet.new()
	var blade := Blade.new()
	blade.swing = 1
	blade.swing_t = 0.29
	pup.attack = blade
	var v = _puppet_visual("sable", pup)
	_vstep(v)
	blade.swing = 2
	blade.swing_t = 0.0
	_vstep(v)
	var chained: bool = v.anim == "slash2" and is_equal_approx(v._blend_len, SpriteVisual.CHAIN_BLEND)
	blade.swing_t = 0.15
	_vstep(v)
	pup.hurt = "hurt"
	_vstep(v)
	var cut: bool = v.anim == "hurt" and v._blend_len == 0.0
	v.queue_free()
	_check(chained and cut, "a chained combo cut eases into the next one, a hit cuts straight in")
	# A shot cuts into the stance at once; when it ends, the weapon comes down eased.
	pup = Puppet.new()
	pup.attack = Guns.new()
	v = _puppet_visual("echo", pup)
	_vstep(v, 2)
	pup.shoot_pose_timer = 0.2
	_vstep(v)
	var into: bool = v.anim == "idle_shoot" and v._blend_len == 0.0
	_vstep(v, 12)
	var out: bool = v.anim == "idle" and is_equal_approx(v._blend_len, SpriteVisual.STANCE_BLEND)
	pup.shoot_pose_timer = 0.2
	_vstep(v)
	var again: bool = v.anim == "idle_shoot" and v._blend_len == 0.0
	v.queue_free()
	_check(into and out and again, "a shot cuts into the stance at once, the weapon comes down eased after it")
	# Landed mid-spin, off a ledge mid-combo, off the wall mid-cut: the body does what it
	# is doing (no tumbling on the floor, no standing cut in the air), the sword arm
	# still on the blade.
	var bad := []
	for case in [[4, true, "idle"], [1, false, "fall"], [3, false, "fall"], [6, false, "fall"]]:
		pup = Puppet.new()
		blade = Blade.new()
		blade.swing = case[0]
		blade.swing_t = 0.4 * blade.swing_len
		pup.attack = blade
		pup.on_floor = case[1]
		pup.velocity = Vector2.ZERO if case[1] else Vector2(0, 200)
		v = _puppet_visual("sable", pup)
		_vstep(v, 2)
		if v.anim != case[2] or not v._armed or not is_equal_approx(v._arm_angle, SpriteVisual._swing_angle_at(case[0], 0.4)):
			bad.append([case[0], v.anim, v._armed])
		v.queue_free()
	_check(bad.is_empty(), "a slash the body cannot play where it is gives way to what it does, the arm on the blade (%s)" % str(bad))
	# Effects and clips on the base animation: dash smoke under a dash shot and under the
	# dash slash, landing dust under a landing in the stance (once), the dash brake after
	# a dash slash.
	pup = Puppet.new()
	pup.attack = Guns.new()
	v = _puppet_visual("echo", pup)
	_vstep(v)
	pup.dashing = true
	pup.shoot_pose_timer = 0.3
	var seen := {}
	var counts := {}
	var anims := {}
	for i in 16:
		_vstep(v)
		anims[v.anim] = true
		_fx_spawned(v, seen, counts)
	var dash_smoke: int = counts.get("dash_smoke", 0)
	pup.dashing = false
	pup.on_floor = false
	pup.velocity = Vector2(0, 200)
	_vstep(v, 3)
	pup.on_floor = true
	pup.velocity = Vector2.ZERO
	pup.shoot_pose_timer = 0.3
	counts = {}
	var land_in := ""
	for i in 12:
		_vstep(v)
		if land_in == "" and v.anim.begins_with("land"):
			land_in = v.anim
		_fx_spawned(v, seen, counts)
	v.queue_free()
	_check(anims.has("dash_shoot") and dash_smoke >= 2 and land_in == "land_shoot" and counts.get("land_dust", 0) == 1,
			"dash smoke under a dash shot (%d) and one landing dust under a landing in the stance (%s, %d)"
			% [dash_smoke, land_in, counts.get("land_dust", 0)])
	pup = Puppet.new()
	blade = Blade.new()
	blade.swing = 5
	pup.attack = blade
	pup.dashing = true
	v = _puppet_visual("sable", pup)
	counts = {}
	for i in 16:
		blade.swing_t = (i + 1) / 16.0 * blade.swing_len
		_vstep(v)
		_fx_spawned(v, seen, counts)
	blade.swing = 0
	pup.dashing = false
	_vstep(v)
	var after_dash: String = v.anim
	v.queue_free()
	_check(counts.get("dash_smoke", 0) >= 2 and after_dash == "dash_end",
			"the dash slash raises dash smoke (%d) and ends in the dash brake (%s)" % [counts.get("dash_smoke", 0), after_dash])
	# Benched in a shooting stance's transition clip, tagged back in standing: no stale
	# brake or landing replayed.
	var stale := []
	for case in ["dash_start", "land"]:
		pup = Puppet.new()
		pup.attack = Guns.new()
		v = _puppet_visual("echo", pup)
		pup.visual = v
		_vstep(v)
		pup.shoot_pose_timer = 0.3
		if case == "land":
			pup.on_floor = false
			pup.velocity = Vector2(0, 200)
			_vstep(v, 3)
			pup.on_floor = true
			pup.velocity = Vector2.ZERO
		else:
			pup.dashing = true
		_vstep(v)
		var benched_in: String = v.anim
		var other := Gunner.new()
		pup.visual = other
		_vstep(v, 30)
		pup.dashing = false
		pup.visual = v
		var back := []
		for i in 8:
			_vstep(v)
			back.append(v.anim)
		if benched_in != case + SpriteVisual.SHOOT or back.any(func(a) -> bool: return a != "idle"):
			stale.append([benched_in, back.slice(0, 3)])
		v.queue_free()
	_check(stale.is_empty(), "a visual benched in a stance's clip comes back on what the player does now (%s)" % str(stale))
	# Tagged in while the partner's shot timer still runs (a visual made on the tag): no
	# stance, kick or muzzle flash until this character fires.
	pup = Puppet.new()
	pup.attack = Guns.new()
	pup.shoot_pose_timer = 0.25
	v = _puppet_visual("echo", pup)
	pup.visual = v
	counts = {}
	var inherited := []
	for i in 4:
		_vstep(v)
		inherited.append(v.anim)
		_fx_spawned(v, seen, counts)
	var quiet: bool = not inherited.any(func(a) -> bool: return a.ends_with(SpriteVisual.SHOOT)) \
			and v._kick_amount() == 0.0 and counts.is_empty()
	pup.shoot_pose_timer = 0.3
	_vstep(v)
	_fx_spawned(v, seen, counts)
	var own: bool = v.anim.ends_with(SpriteVisual.SHOOT) and counts.get("muzzle_echo", 0) == 1
	v.queue_free()
	_check(quiet and own, "a partner's shot is not this character's: no stance, kick or flash (%s), its own shot is (%s)"
			% [str(inherited), str(counts)])
	# ECHO aiming diagonally up: the arm behind the head; straight up: raised beside it
	# (test_attack_motion_fixes); level: in front.
	pup = Puppet.new()
	var guns := Guns.new()
	pup.attack = guns
	pup.shoot_pose_timer = 0.3
	v = _puppet_visual("echo", pup)
	var behind := []
	for dir in [Vector2(0, -1), Vector2(1, -1).normalized(), Vector2(1, 0)]:
		guns.dir = dir
		pup.shoot_pose_timer = 0.3
		_vstep(v)
		behind.append(v._arm_behind)
	v.queue_free()
	_check(behind == [false, true, false], "ECHO's pistol arm goes behind the head aiming diagonally up only (%s)" % str(behind))
	# Brave IX's beam (and a trail's edge) stops where the figure is cut under the feet.
	var beam: Array = SpriteVisual.above_floor(Vector2(6, -22), Vector2(9, 9), 2.0)
	var under: Array = SpriteVisual.above_floor(Vector2(6, 5), Vector2(9, 9))
	_check(beam.size() == 2 and is_equal_approx((beam[1] as Vector2).y, SpriteVisual.CLIP_BELOW - 2.0) and under.is_empty(),
			"a blade drawn by the visual stops at the figure's floor cut")
	await process_frame


## Round-2 motion fixes: ECHO's raised pistol (arm beside the head, the far hand bracing
## it, the shot from its barrel), braced hands staying on the weapon through every stance
## and kick, the kick on the shot's own frame, a special pausing a swing without freezing
## the cut on screen, and recoveries that keep joints closed and step the feet.
func test_attack_motion_fixes() -> void:
	# ECHO aiming straight up: the arm raised in front of the head (not hidden behind it),
	# the face moved clear of it, the far hand on the raised arm; diagonally up: the far
	# hand on the pistol's grip. Up from every stance frame, the shot leaves the drawn
	# barrel.
	var pup := Puppet.new()
	var guns := Guns.new()
	guns.dir = Vector2(0, -1)
	pup.attack = guns
	pup.shoot_pose_timer = 0.3
	var v = _puppet_visual("echo", pup)
	_vstep(v, 3)
	v._kick_t = 99.0
	_vstep(v)
	var head: int = v._parts[v._head_part].get_index()
	var fore: int = v._parts[v._arm_fore].get_index()
	var up_hand: float = _far_hand(v).distance_to(v._far_grip)
	var on_arm: float = _seg_dist(v._far_grip, v._drawn.shoulder, v._parts[v._arm_fore].position / v._texels)
	var line_x: float = (v._parts[v._arm_fore].position / v._texels).x
	var neck_x: float = (v._parts[v._head_part].position / v._texels).x
	var up_tip: float = v._drawn.tip.distance_to(v.pistol_tip(Vector2(0, -1)))
	guns.dir = Vector2(1, -1).normalized()
	pup.shoot_pose_timer = 0.3
	_vstep(v)
	v._kick_t = 99.0
	_vstep(v)
	var diag_hand: float = _far_hand(v).distance_to(v._far_grip)
	var diag_slide: float = v._far_slide
	v.queue_free()
	_check(fore > head and up_hand < 0.6 and on_arm < 2.0,
			"ECHO aiming up: the arm raised in front of the head, the far hand bracing it (%.2f from its hold, %.2f off the arm)"
			% [up_hand, on_arm])
	_check(neck_x - line_x >= SpriteVisual.HEAD_CLEAR - SpriteVisual.HEAD_RAISED_MAX - 0.05 and up_tip < 0.05,
			"the face clears the raised arm (neck %.1f in front of its line) and the shot leaves its barrel (%.3f)"
			% [neck_x - line_x, up_tip])
	_check(diag_hand < 0.6 and diag_slide == 0.0,
			"ECHO aiming diagonally up: the far hand on the pistol's grip (%.2f)" % diag_hand)
	# Braced hands (IX's buster, Ranger's rifle, ECHO's pistol) on the weapon in every
	# stance frame and through the biggest kick, slid along it at most a little (Ranger's
	# low-slung rifle is held further back where the far arm is short of its fore-grip).
	var worst := 0.0
	var slid := [0.0, 0.0]
	var at := ""
	for id in ["ix", "echo"]:
		var rig: Dictionary = SpriteVisual.rig(id)
		for variant in rig.variants:
			if rig.rigs[variant].get("far_arm") == null:
				continue
			pup = Puppet.new()
			pup.attack = Guns.new() if id == "echo" else null
			if id == "echo":
				pup.attack.dir = Vector2(1, -1).normalized()
			pup.shoot_pose_timer = 99.0
			v = _puppet_visual(id, pup, variant)
			_vstep(v)
			for name in rig.anims:
				if not String(name).ends_with(SpriteVisual.SHOOT):
					continue
				for f in rig.anims[name].frames:
					for kicked in [false, true]:
						v._kick_level = 2
						v._kick_t = SpriteVisual.KICK_RISE if kicked else 99.0
						v.pose_frame(int(f), true, v._arm_angle)
						var off: float = _far_hand(v).distance_to(v._far_grip)
						if off > worst:
							at = "%s/%s %s %d%s" % [id, variant, name, f, " kicked" if kicked else ""]
						worst = maxf(worst, off)
						# Ranger's rifle hangs low across the body: its hold slides back along it.
						if variant != "ranger":
							slid[1 if kicked else 0] = maxf(slid[1 if kicked else 0], v._far_slide)
			v.queue_free()
	_check(worst < 0.35 and slid[0] <= 1.0 and slid[1] <= SpriteVisual.GRIP_SLIDE,
			"braced hands stay on the weapon in every stance frame and through the biggest kick (%.2f off%s; slid along it at most %.2f, %.2f kicked)"
			% [worst, "" if at == "" else " at " + at, slid[0], slid[1]])
	# ECHO aiming diagonally down (in the air): the far hand braces the near forearm from
	# above and gets there in every stance frame, kicked or not (reaching for the pistol's
	# grip instead, it stopped 0.64 short).
	pup = Puppet.new()
	pup.attack = Guns.new()
	pup.attack.dir = Vector2(1, 1).normalized()
	pup.shoot_pose_timer = 99.0
	v = _puppet_visual("echo", pup)
	_vstep(v)
	var down_off := 0.0
	var off_fore := 0.0
	var echo_anims: Dictionary = SpriteVisual.rig("echo").anims
	for name in echo_anims:
		if not String(name).ends_with(SpriteVisual.SHOOT):
			continue
		for f in echo_anims[name].frames:
			for kicked in [false, true]:
				v._kick_level = 0
				v._kick_t = SpriteVisual.KICK_RISE if kicked else 99.0
				v.pose_frame(int(f), true, v._arm_angle)
				down_off = maxf(down_off, _far_hand(v).distance_to(v._far_grip))
				off_fore = maxf(off_fore, _seg_dist(v._far_grip, v._parts[v._arm_fore].position / v._texels, v._drawn.tip))
	v.queue_free()
	_check(down_off < 0.1 and off_fore < 2.0,
			"ECHO aiming diagonally down: the far hand gets to its brace on the near forearm in every stance frame (%.2f short, %.2f off the forearm)"
			% [down_off, off_fore])
	# All the way through every kick (plain, mid and full charge; kick amounts 1 down to 0
	# by 0.05) from every IX stance frame: the far hand's hold slides along the buster
	# smoothly (it jumped about 3.5 units partway through a charged kick) and the far
	# elbow stays on its side of the shoulder-hand line (it flipped out in front of the
	# buster, then snapped back under the wrist).
	var hold_jump := 0.0
	var flips := 0
	var hold_at := ""
	var ix_rig: Dictionary = SpriteVisual.rig("ix")
	for variant in ix_rig.variants:
		if ix_rig.rigs[variant].get("far_arm") == null:
			continue
		pup = Puppet.new()
		pup.shoot_pose_timer = 99.0
		v = _puppet_visual("ix", pup, variant)
		_vstep(v)
		for name in ix_rig.anims:
			if not String(name).ends_with(SpriteVisual.SHOOT):
				continue
			for f in ix_rig.anims[name].frames:
				for level in SpriteVisual.KICK.size():
					v._kick_level = level
					var prev := []
					for i in 21:
						v._kick_t = _kick_time(level, 1.0 - i * 0.05)
						v.pose_frame(int(f), true, 0.0)
						var now := _far_hold(v)
						if not prev.is_empty():
							var d: float = absf(float(now[0]) - float(prev[0]))
							if d > hold_jump:
								hold_jump = d
								hold_at = "%s %s %d level %d kick %.2f" % [variant, name, f, level, v._kick_amount()]
							if now[1] != prev[1]:
								flips += 1
						prev = now
		v.queue_free()
	_check(hold_jump < 0.6 and flips == 0,
			"through every kick the far hand slides along the buster smoothly (at most %.2f per 0.05 of kick%s) and its elbow never flips over (%d flips)"
			% [hold_jump, "" if hold_at == "" else ", " + hold_at, flips])
	# The kick is on the shot's own frame, full the frame after.
	pup = Puppet.new()
	pup.attack = Guns.new()
	v = _puppet_visual("echo", pup)
	_vstep(v, 3)
	pup.shoot_pose_timer = 0.2
	_vstep(v)
	var k0: float = v._kick_amount()
	_vstep(v)
	var k1: float = v._kick_amount()
	v.queue_free()
	_check(k0 >= SpriteVisual.KICK_START - 0.01 and k1 > 0.99, "the kick shows on the shot's frame (%.2f), full the next (%.2f)" % [k0, k1])
	# Brave Dive started mid-swing pauses the swing: the body jumps and falls with the arm
	# put away (no cut or trail frozen on screen), and the cut comes back after.
	pup = Puppet.new()
	var blade := Blade.new()
	blade.swing = 1
	blade.ix_mode = true
	blade.style = 3
	blade.swing_t = 0.05 * blade.swing_len
	pup.attack = blade
	pup.shoot_pose_timer = 0.3
	v = _puppet_visual("ix", pup, "brave")
	_vstep(v)
	var cut_before: String = v.anim
	pup.special_kind = "dive"
	pup.on_floor = false
	pup.velocity = Vector2(0, -200)
	_vstep(v, 3)
	var during: String = v.anim
	var armed: bool = v._armed or v._swinging(pup) != null
	pup.special_kind = ""
	pup.on_floor = true
	pup.velocity = Vector2.ZERO
	_vstep(v)
	var after: String = v.anim
	v.queue_free()
	_check(cut_before == "slash1" and during == "jump" and not armed and after == "slash1",
			"a special mid-swing has the body (%s -> %s, arm %s) and the cut resumes after (%s)" % [cut_before, during, armed, after])
	# Recoveries: no joint opens further than at either end; the feet step (the one
	# travelling lifts, none dips under its path, the first frame does not jump), and a
	# ground slash steps in instead of swapping the feet in one frame.
	var bad := []
	for case in [["sable", "neutral", 3, false, "idle"], ["sable", "neutral", 1, false, "idle"],
			["ix", "brave", 3, false, "idle"], ["sable", "neutral", 5, true, "crouch"]]:
		pup = Puppet.new()
		blade = Blade.new()
		blade.ix_mode = case[0] == "ix"
		blade.style = 3 if case[0] == "ix" else 0
		pup.attack = blade
		pup.crouching = case[3]
		v = _puppet_visual(case[0], pup, case[1])
		_vstep(v, 10)
		var ankles_idle := _ankles(v)
		blade.swing = case[2]
		blade.low = case[3]
		# Entry: the largest share of a foot's way into the slash covered in one frame.
		var entry := 0.0
		var steps := []
		var prev := ankles_idle
		for i in 20:
			blade.swing_t = (i + 0.5) / 20.0 * blade.swing_len
			_vstep(v)
			var now := _ankles(v)
			if i < 8:
				var moved := []
				for li in now.size():
					moved.append((now[li] as Vector2).distance_to(prev[li]))
				steps.append(moved)
			if i == 7:
				for li in now.size():
					var way: float = (now[li] as Vector2).distance_to(ankles_idle[li])
					for st in steps:
						if way > 3.0:
							entry = maxf(entry, st[li] / way)
			prev = now
		var last := _ankles(v)
		blade.swing = 0
		blade.low = false
		var frames := []
		for i in 30:
			_vstep(v)
			frames.append([_ankles(v), v._blend_w])
		var settled := _joint_locals(v)
		# Replay the gaps against the settled pose: a second visual through the same steps.
		var end_ankles: Array = frames[-1][0]
		var jump := 0.0
		var lift := []
		var dip := 0.0
		for li in last.size():
			jump = maxf(jump, (frames[0][0][li] as Vector2).distance_to(last[li]))
			var floor_y: float = maxf(last[li].y, end_ankles[li].y)
			var travel: float = absf(end_ankles[li].x - last[li].x)
			# Lift: the most the foot rises above the straight line between where it
			# starts and ends (a foot that steps up onto a kneel rises with the line).
			var over := 0.0
			for fr in frames:
				dip = maxf(dip, fr[0][li].y - floor_y)
				if travel > 0.01:
					var u := clampf(absf(fr[0][li].x - last[li].x) / travel, 0.0, 1.0)
					over = maxf(over, lerpf(last[li].y, end_ankles[li].y, u) - fr[0][li].y)
			lift.append([snappedf(travel, 0.1), snappedf(over, 0.1)])
		var lifted := lift.all(func(l) -> bool: return l[0] < 3.0 or l[1] >= 0.75)
		v.queue_free()
		# Joint gaps during the recovery, measured on a fresh visual against the settled locals.
		pup = Puppet.new()
		blade = Blade.new()
		blade.ix_mode = case[0] == "ix"
		blade.style = 3 if case[0] == "ix" else 0
		pup.attack = blade
		pup.crouching = case[3]
		v = _puppet_visual(case[0], pup, case[1])
		_vstep(v, 10)
		blade.swing = case[2]
		blade.low = case[3]
		for i in 20:
			blade.swing_t = (i + 0.5) / 20.0 * blade.swing_len
			_vstep(v)
		var g0: float = _joint_gaps(v, settled)
		blade.swing = 0
		blade.low = false
		var during_gap := 0.0
		var g1 := 0.0
		for i in 30:
			_vstep(v)
			var g: float = _joint_gaps(v, settled)
			during_gap = maxf(during_gap, g)
			g1 = g
		v.queue_free()
		if during_gap > maxf(g0, g1) + 0.05 or not lifted or dip > 0.3 or jump > 2.5 or entry > 0.6:
			bad.append([case[0], case[2], "gap %.2f (ends %.2f %.2f)" % [during_gap, g0, g1], "lift %s" % str(lift),
					"dip %.2f" % dip, "jump %.2f" % jump, "entry %.2f of the way in a frame" % entry])
	_check(bad.is_empty(), "recoveries keep joints closed and step the feet, slashes step in (%s)" % str(bad))
	await process_frame


## The far hand's position as drawn (world units, facing right).
func _far_hand(v) -> Vector2:
	var fa: Dictionary = v._cur.far_arm
	for fp in v._far_parts:
		if fp[1] == "elbow":
			var s: Sprite2D = v._parts[fp[0]]
			return s.position / v._texels + Vector2.RIGHT.rotated(s.rotation + float(fp[2])) * float(fa.fore)
	return Vector2(INF, INF)


## The far hand's hold as posed: [where along the weapon (units from the drawn fist
## towards its tip), the elbow's side of the shoulder-hand line (1 / -1)].
func _far_hold(v) -> Array:
	var fist: Vector2 = v._drawn.fist
	var along: float = (v._far_grip - fist).dot((v._drawn.tip - fist).normalized())
	var sh := Vector2.ZERO
	var elbow := Vector2.ZERO
	for fp in v._far_parts:
		if fp[1] == "shoulder":
			sh = v._parts[fp[0]].position / v._texels
		else:
			elbow = v._parts[fp[0]].position / v._texels
	return [along, 1 if (_far_hand(v) - sh).cross(elbow - sh) >= 0.0 else -1]


## The time into a kick of `level` at which it has eased back to amount `k` (0..1).
static func _kick_time(level: int, k: float) -> float:
	var length: float = SpriteVisual.KICK[level][0]
	var lo := 0.0
	var hi := 1.0
	for i in 30:
		var u := (lo + hi) * 0.5
		if 1.0 - u * u * (3.0 - 2.0 * u) > k:
			lo = u
		else:
			hi = u
	return SpriteVisual.KICK_RISE + (lo + hi) * 0.5 * (length - SpriteVisual.KICK_RISE)


## Distance from `p` to the line through a and b.
static func _line_dist(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := (b - a).normalized()
	return absf((p - a).cross(ab))


## Distance from `p` to the segment a-b.
static func _seg_dist(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
	return p.distance_to(a + ab * t)


## Ankles as drawn (world units): each leg's boot turned onto its joint tip.
func _ankles(v) -> Array:
	var out := []
	for leg in v._legs:
		var b: int = leg[1]
		out.append(v._parts[b].transform * v._tips[b] / v._texels)
	return out


## Each limb joint's child pivot in its parent's frame (elbows, knees, the neck).
func _joint_locals(v) -> Dictionary:
	var out := {}
	for i in v._parts.size():
		var name: String = v._cur.parts[i].name
		if v._parent[i] >= 0 and name in ["n_fore", "f_fore", "n_boot", "f_boot", "head"]:
			out[i] = v._parts[v._parent[i]].transform.affine_inverse() * v._parts[i].position
	return out


## How far the visible limb joints open (world units): each child's pivot from its
## parent's bone, the segment from the parent's pivot to where `locals` (a settled pose)
## puts the joint on it. A joint pushed into its bone (overlapping) is closed.
func _joint_gaps(v, locals: Dictionary) -> float:
	var worst := 0.0
	for i in locals:
		var up: int = v._parent[i]
		if v._parts[i].visible and v._parts[up].visible:
			var xf: Transform2D = v._parts[up].transform
			worst = maxf(worst, _seg_dist(v._parts[i].position, xf.origin, xf * locals[i]) / v._texels)
	return worst


## Counts the sprite effects (art/fx strips) under `node` not seen before, by name.
func _fx_spawned(node: Node, seen: Dictionary, counts: Dictionary) -> void:
	for c in node.get_children():
		if c is SpriteFx and not seen.has(c.get_instance_id()):
			seen[c.get_instance_id()] = true
			var name := "?"
			for k in SpriteFx._tex:
				if SpriteFx._tex[k] == c.texture:
					name = String(k)
			counts[name] = counts.get(name, 0) + 1
		_fx_spawned(c, seen, counts)


# --- helpers ---------------------------------------------------------------------

## Presses attack at the second half of each swing: COMBO1 -> COMBO2 -> COMBO3.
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


func _lo(h: String, b: String, a: String, l: String) -> Dictionary:
	return {"head": h, "body": b, "arm": a, "leg": l}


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


## Presses jump for `hold` frames and returns the highest rise within `frames`.
func _max_rise(p, frames: int, hold: int) -> float:
	var y0: float = p.position.y
	var top := y0
	p.in_jump = true
	for i in frames:
		await physics_frame
		if i == hold:
			p.in_jump = false
		top = minf(top, p.position.y)
	p.in_jump = false
	return y0 - top


func _wait_land(p, limit := 150) -> void:
	for i in limit:
		if p.is_on_floor():
			return
		await physics_frame


func _count_shots(level: int) -> int:
	var n := 0
	for s in get_nodes_in_group("player_shot"):
		if s.level == level and not s.is_queued_for_deletion():
			n += 1
	return n


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _free(w: Node) -> void:
	for s in get_nodes_in_group("player_shot"):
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
