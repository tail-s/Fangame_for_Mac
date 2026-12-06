extends Node
## Debug helper: scripted tour of every screen and system, saving screenshots to
## `out_dir`, then quits. Runs on an in-memory save (main turns saving off), so the
## player's save file is never touched.
## Run: godot --path game -- --autoshot=/absolute/output/dir
##
## Shots are the window as rendered. main pins the window to 1536x864 (16:9: the
## 384x216 design view at 4 px per unit) and never goes fullscreen; add
## `--view=2940x1846` to capture the taller view of the fullscreen MacBook Air 13".
## The canvas is stretched to the window, so image pixels = canvas coordinates x the
## viewport's stretch transform: every crop goes through _to_px() / _px_size().

const ArmorData = preload("res://scripts/armor/armor_data.gd")
const N := "neutral"

var out_dir := ""
var main: Node
## --gallery=<dir>: generic tour of every registered stage instead of the scripted one.
var gallery := false
## --portraits=<dir>: captures each boss (main and hidden) right after its intro,
## cropped 80x56 around it over its own stage background, mirrored to face right.
## These become art/portraits/<id>.png (stage select, boss cut-in).
var portraits := false
## --moves=<dir>: armor move look-dev. For each armor set (ArmorData.ARMORS) captures
## charge, charged shot, special (two moments) and a movement move,
## cropped around IX, into moves_<family>_<move>.png and one moves.png sheet.
var moves := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	DirAccess.make_dir_recursive_absolute(out_dir)
	if portraits:
		_portraits.call_deferred()
	elif moves:
		_moves.call_deferred()
	elif gallery:
		_gallery.call_deferred()
	else:
		_tour.call_deferred()


func _p():
	var p = main.player
	p.scripted = true
	p.god_mode = true
	return p


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func _portraits() -> void:
	Game.unlock_all()
	Game.set_party(["ix"])
	for s in main.stages:
		for kind in ["main", "hidden"]:
			Game.data["cleared"] = main.stages.map(func(st): return st.id).filter(func(id): return id != s.id)
			Game.data["cleared"].append("hidden_eclipse")
			main.start_stage(s.id)
			await _frames(20)
			if not main.level.has_arena(kind) or s.get("boss" if kind == "main" else "hidden_boss", "") == "":
				continue
			if kind == "hidden":
				Game.data["cleared"] = main.stages.map(func(st): return st.id)
				if s.get("hidden_id", "") == "fragment":
					Game.data["cleared"].append("hidden_eclipse")
			var arena: Rect2 = main.level.arenas[kind].rect
			await _teleport(Vector2(arena.position.x + 48.0, arena.end.y - 2.0))
			main._on_boss_trigger(kind)
			var waited := 0
			await _frames(60)
			while main.boss != null and main.boss.get("active") == false and waited < 240:
				await _frames(1)
				waited += 1
			await _frames(3)
			if main.boss == null:
				continue
			main.hud.visible = false
			main.player.visible = false
			# The boss cut-in band may still be sliding out over the room.
			for c in main.get_children():
				if c.get_script() == main.BossCutin:
					c.visible = false
			RenderingServer.force_draw(false)
			var img := get_viewport().get_texture().get_image()
			# 80x56 world units, the boss 40 from the left and 32 from the top.
			var sp: Vector2 = main.boss.get_global_transform_with_canvas().origin
			var r := _px_rect(sp - Vector2(40, 32), Vector2(80, 56), img)
			var crop := img.get_region(r)
			crop.convert(Image.FORMAT_RGBA8)
			# Portraits stay at game-pixel size (80x56).
			crop.resize(80, 56, Image.INTERPOLATE_NEAREST)
			crop.flip_x()
			var id: String = s.id if kind == "main" else s.get("hidden_id", s.id)
			crop.save_png(out_dir.path_join(id + ".png"))
			print("portrait: ", id)
			main.hud.visible = true
			main.player.visible = true
			if is_instance_valid(main.boss):
				main.boss.queue_free()
			main.boss = null
			main._in_boss = false
			await _frames(3)
	get_tree().quit()


# --- canvas -> image ------------------------------------------------------------------

## Image (window) pixel of a canvas position: what get_global_transform_with_canvas()
## returns still lacks the window stretch.
func _to_px(canvas_pos: Vector2) -> Vector2:
	return get_viewport().get_stretch_transform() * canvas_pos


## Image pixels covered by `units` world units (whole pixels).
func _px_size(units: Vector2) -> Vector2i:
	return Vector2i((get_viewport().get_stretch_transform().get_scale() * units).round())


## Image rect of the canvas rect at `canvas_pos` (top-left) x `units`, moved (not
## shrunk) to stay inside the image when it can.
func _px_rect(canvas_pos: Vector2, units: Vector2, img: Image) -> Rect2i:
	var size := _px_size(units).min(img.get_size())
	var pos := Vector2i(_to_px(canvas_pos).round()).clamp(Vector2i.ZERO, img.get_size() - size)
	return Rect2i(pos, size)


## Move cell in world units, and in image pixels (set when a moves run starts: 448x320
## in the 1536x864 capture window).
const MOVE_CELL_GAME := Vector2i(112, 80)
var MOVE_CELL := Vector2i.ZERO
const MOVE_COLS := ["charge", "shot", "special", "special2", "move"]


## Crop around the player (offset forward by `ahead` units) into a cell image; `cell`
## (world units) and `up` (units above the feet to centre on) widen it for big moves.
func _move_crop(ahead := 8.0, cell := Vector2i.ZERO, up := 20.0) -> Image:
	RenderingServer.force_draw(false)
	var img := get_viewport().get_texture().get_image()
	img.convert(Image.FORMAT_RGBA8)
	var p = main.player
	var sp: Vector2 = p.get_global_transform_with_canvas().origin
	var units := Vector2(MOVE_CELL_GAME if cell == Vector2i.ZERO else cell)
	var centre := sp + Vector2(ahead * p.visual_facing(), -up)
	return img.get_region(_px_rect(centre - units * 0.5, units, img))


func _moves() -> void:
	Game.unlock_all()
	Game.unlock_ultimate()
	Game.set_party(["ix"])
	main.start_stage("training")
	await _frames(30)
	main.hud.visible = false
	MOVE_CELL = _px_size(Vector2(MOVE_CELL_GAME))
	var sheet := Image.create(MOVE_CELL.x * MOVE_COLS.size(), MOVE_CELL.y * ArmorData.ARMORS.size(), false, Image.FORMAT_RGBA8)
	sheet.fill(Color("101b36"))
	var row := 0
	for fam in ArmorData.ARMORS:
		_wear(fam)
		await _frames(2)
		var cells := {}
		# Charge to level 2, then fire.
		await _teleport(Vector2(600, 270))
		var p = _p()
		p.facing = 1
		p.in_shoot = true
		await _frames(84)
		cells["charge"] = _move_crop()
		p.in_shoot = false
		await _frames(7)
		cells["shot"] = _move_crop(40.0)
		await _frames(40)
		# Special: two moments (Brave Dive: the rise, then the dive).
		if fam != N:
			await _teleport(Vector2(1500, 96) if fam == "brave" else Vector2(1660, 270))
			p = _p()
			p.facing = 1
			p.set_core(100.0)
			p.in_special = true
			if fam == "brave":
				await _frames(9)
				p.in_special = false
				cells["special"] = _move_crop(0.0)
				var waited := 0
				while p.special_phase < 1 and waited < 90:
					await _frames(1)
					waited += 1
				await _frames(4)
				cells["special2"] = _move_crop(0.0)
			else:
				await _frames(6)
				p.in_special = false
				cells["special"] = _move_crop(10.0)
				await _frames(10)
				cells["special2"] = _move_crop(10.0)
			_release()
			await _frames(50)
		# Movement: Boost flight, Brave / Ultimate air dash, others ground dash.
		await _teleport(Vector2(600, 270))
		p = _p()
		p.facing = 1
		p.set_core(100.0)
		p.in_dir = 1
		if fam == "boost":
			p.in_jump = true
			await _frames(20)
			p.in_jump = false
			await _frames(2)
			p.in_jump = true
			await _frames(16)
		elif fam in ["ultimate", "brave"]:
			p.in_jump = true
			await _frames(10)
			p.in_dash = true
			await _frames(7)
		else:
			p.in_dash = true
			await _frames(9)
		cells["move"] = _move_crop(0.0)
		_release()
		await _frames(50)
		for ci in MOVE_COLS.size():
			var key: String = MOVE_COLS[ci]
			if not cells.has(key):
				continue
			var cell: Image = cells[key]
			sheet.blit_rect(cell, Rect2i(Vector2i.ZERO, cell.get_size()), Vector2i(ci * MOVE_CELL.x, row * MOVE_CELL.y))
			cell.save_png(out_dir.path_join("moves_%s_%s.png" % [fam, key]))
		print("moves: ", fam, " ", cells.keys())
		row += 1
	sheet.save_png(out_dir.path_join("moves.png"))
	_wear("neutral")
	await _moves_chars()
	await _moves_low()
	get_tree().quit()


## Crouch shots (IX, ECHO) and SABLE's finishing slash, as moves_low_<id>.png.
func _moves_low() -> void:
	for id in ["ix", "echo", "sable"]:
		Game.set_party([id])
		main.start_stage("training")
		await _frames(30)
		main.hud.visible = false
		if id == "ix":
			_wear(N)
			await _frames(2)
		await _teleport(Vector2(600, 270))
		var p = _p()
		p.facing = 1
		if id == "sable":
			# The three combo slashes, mid-swing, in a wide crop.
			var waits := [6, 7, 10]
			for i in 3:
				await _tap("in_shoot")
				await _frames(waits[i])
				var big := _move_crop(24.0, Vector2i(150, 120), 34.0)
				big.save_png(out_dir.path_join("moves_low_sable_%d.png" % (i + 1)))
				await _frames(2)
			await _frames(2)
		else:
			p.in_down = true
			await _frames(8)
			await _tap("in_shoot")
			await _frames(5)
		var cell := _move_crop(30.0)
		p.in_down = false
		cell.save_png(out_dir.path_join("moves_low_%s.png" % id))


const CHAR_COLS := {
	"sable": ["flash", "crush", "counter", "air", "dash"],
	"echo": ["fire", "aim_up", "copy", "turret", "transform"],
}


## SABLE (sword styles, parry counter, air spin, dash slash) and ECHO (rapid fire,
## aim, copy round, turret form, transform) into moves_chars.png.
func _moves_chars() -> void:
	var sheet := Image.create(MOVE_CELL.x * 5, MOVE_CELL.y * 2, false, Image.FORMAT_RGBA8)
	sheet.fill(Color("101b36"))
	var rows := [await _moves_sable(), await _moves_echo()]
	for r in rows.size():
		var id: String = ["sable", "echo"][r]
		var cols: Array = CHAR_COLS[id]
		for ci in cols.size():
			if not rows[r].has(cols[ci]):
				continue
			var cell: Image = rows[r][cols[ci]]
			sheet.blit_rect(cell, Rect2i(Vector2i.ZERO, cell.get_size()), Vector2i(ci * MOVE_CELL.x, r * MOVE_CELL.y))
			cell.save_png(out_dir.path_join("moves_%s_%s.png" % [id, cols[ci]]))
		print("moves: ", id, " ", rows[r].keys())
	sheet.save_png(out_dir.path_join("moves_chars.png"))


func _tap(field: String) -> void:
	var p = _p()
	p.set(field, true)
	await _frames(1)
	p.set(field, false)


func _moves_sable() -> Dictionary:
	Game.set_party(["sable"])
	main.start_stage("training")
	await _frames(30)
	main.hud.visible = false
	var cells := {}
	await _teleport(Vector2(600, 270))
	var p = _p()
	p.facing = 1
	p.attack.style = 0
	await _tap("in_shoot")
	await _frames(5)
	cells["flash"] = _move_crop(10.0)
	await _frames(30)
	p.attack.style = 1
	await _saber_combo(1)
	cells["crush"] = _move_crop(10.0)
	await _frames(40)
	p.attack.style = 2
	p.attack.parry_t = 0.3
	p.attack.try_parry()
	await _frames(6)
	cells["counter"] = _move_crop(10.0)
	await _frames(40)
	p.in_jump = true
	await _frames(10)
	await _tap("in_shoot")
	await _frames(7)
	cells["air"] = _move_crop(0.0)
	_release()
	await _frames(40)
	await _teleport(Vector2(600, 270))
	p = _p()
	p.facing = 1
	p.attack.style = 0
	p.in_dash = true
	await _frames(3)
	await _tap("in_shoot")
	await _frames(6)
	cells["dash"] = _move_crop(14.0)
	_release()
	await _frames(30)
	return cells


func _moves_echo() -> Dictionary:
	Game.set_party(["echo"])
	main.start_stage("training")
	await _frames(30)
	main.hud.visible = false
	var cells := {}
	await _teleport(Vector2(600, 270))
	var p = _p()
	p.facing = 1
	p.in_shoot = true
	await _frames(14)
	cells["fire"] = _move_crop(30.0)
	_release()
	await _frames(30)
	p.in_up = true
	p.in_dir = 1
	p.in_shoot = true
	await _frames(14)
	cells["aim_up"] = _move_crop(8.0)
	_release()
	await _frames(30)
	await _teleport(Vector2(600, 270))
	p = _p()
	p.facing = 1
	await _tap("in_special")
	await _frames(10)
	cells["copy"] = _move_crop(34.0)
	await _frames(40)
	p.attack.copy = "turret"
	await _tap("in_special")
	await _frames(2)
	p.in_shoot = true
	await _frames(12)
	cells["turret"] = _move_crop(20.0)
	_release()
	await _tap("in_special")
	await _frames(30)
	p.attack.copy = "mini"
	await _tap("in_special")
	await _frames(4)
	cells["transform"] = _move_crop(0.0)
	await _frames(30)
	await _tap("in_special")
	await _frames(30)
	return cells


func _shot(shot_name: String) -> void:
	# Force a draw: macOS stops rendering a hidden / occluded window, and waiting
	# for frame_post_draw would then hang the tour.
	RenderingServer.force_draw(false)
	var img := get_viewport().get_texture().get_image()
	img.save_png(out_dir.path_join(shot_name + ".png"))
	print("autoshot: ", shot_name)


func _release() -> void:
	var p = _p()
	p.in_dir = 0
	p.in_jump = false
	p.in_shoot = false
	p.in_dash = false
	p.in_special = false
	p.in_up = false
	p.in_down = false
	p.in_tag = false


func _teleport(pos: Vector2) -> void:
	_release()
	var p = _p()
	p.global_position = pos
	p.velocity = Vector2.ZERO
	p.reset_physics_interpolation()
	var cam: Camera2D = p.get_viewport().get_camera_2d()
	if cam != null:
		cam.reset_smoothing()
	await _frames(3)


func _wear(armor: String) -> void:
	Game.set_armor(armor)


## SABLE 3-hit combo: press during the second half of each swing.
func _saber_combo(extra_frames: int) -> void:
	var p = _p()
	p.in_shoot = true
	await _frames(1)
	p.in_shoot = false
	var presses := 1
	for f in 60:
		await _frames(1)
		var a = p.attack
		if presses < 3 and not p.in_shoot and a.swing == presses and a.swing_t > a.swing_len * 0.5:
			p.in_shoot = true
			presses += 1
		else:
			p.in_shoot = false
		if presses == 3 and a.swing == 3 and a.swing_t > a.swing_len * 0.4:
			break
	await _frames(extra_frames if extra_frames < 3 else 0)


func _tour() -> void:
	main.show_title()
	await _frames(20)
	await _shot("01_title")
	main.show_select()
	await _frames(20)
	await _shot("02_stage_select")

	# Training: capsule pickup.
	main.start_stage("training")
	await _frames(30)
	_p().in_dir = 1
	await _frames(40)
	await _shot("03_capsule_pickup")

	# Armor lab with everything unlocked, Brave armor worn.
	Game.unlock_all()
	_wear("brave")
	main.open_lab()
	await _frames(20)
	await _shot("04_armor_lab")
	main._close_lab()
	await _frames(5)

	# Boost armor: dash jump + air dash, then flight.
	_wear("boost")
	await _teleport(Vector2(560, 270))
	var p = _p()
	p.set_core(100.0)
	p.in_dir = 1
	p.in_dash = true
	p.in_jump = true
	await _frames(14)
	p.in_dash = false
	await _frames(1)
	p.in_dash = true
	await _frames(4)
	await _shot("05_boost_air_dash")
	_release()
	await _frames(30)
	p.in_jump = true
	await _frames(20)
	p.in_jump = false
	await _frames(2)
	p.in_jump = true
	await _frames(14)
	await _shot("06_boost_flight")
	_release()
	await _frames(40)

	# Ranger armor: charged sniper beam.
	_wear("ranger")
	await _teleport(Vector2(600, 270))
	p = _p()
	p.in_shoot = true
	await _frames(85)
	p.in_shoot = false
	await _frames(8)
	await _shot("07_ranger_snipe")

	# Brave armor: BRAVE DIVE.
	_wear("brave")
	await _teleport(Vector2(1500, 96))
	p = _p()
	p.set_core(100.0)
	p.in_special = true
	await _frames(20)
	await _shot("08_brave_dive")
	await _frames(12)
	await _shot("09_brave_dive_waves")
	_release()

	# Boost armor: BOOST DRIVE; then a cracked wall broken by the Defense charge shot.
	_wear("boost")
	await _teleport(Vector2(1660, 270))
	p = _p()
	p.set_core(100.0)
	p.in_special = true
	await _frames(10)
	await _shot("10_boost_drive")
	_release()
	await _frames(40)
	_wear("defense")
	await _teleport(Vector2(1760, 270))
	p = _p()
	p.facing = 1
	p.in_shoot = true
	await _frames(40)
	p.in_shoot = false
	await _frames(14)
	await _shot("11_cracked_wall_broken")

	# Party select, tag combo, SABLE.
	Game.set_party(["ix", "sable"])
	main.show_select()
	main._show_party_select("training")
	await _frames(20)
	await _shot("12_party_select")
	main.start_stage("training")
	await _frames(10)
	await _teleport(Vector2(600, 270))
	p = _p()
	p.register_hit()
	p.in_tag = true
	await _frames(6)
	await _shot("13_tag_combo")
	_release()
	p.in_tag = false
	await _frames(40)
	await _saber_combo(10)
	await _shot("14_sable_combo")
	await _frames(30)
	p = _p()
	p.in_special = true
	await _frames(3)
	await _shot("15_sable_parry")
	_release()
	await _frames(20)

	# ECHO: aimed fire, hover, copy -> mini form through the tunnel.
	Game.set_party(["echo", "ix"])
	main.start_stage("training")
	await _frames(10)
	await _teleport(Vector2(600, 270))
	p = _p()
	p.in_up = true
	p.in_dir = 1
	p.in_shoot = true
	await _frames(16)
	await _shot("16_echo_aim_diagonal")
	_release()
	p.in_up = false
	await _frames(20)
	p.in_jump = true
	await _frames(30)
	p.in_jump = false
	await _frames(2)
	p.in_jump = true
	p.in_shoot = true
	await _frames(14)
	await _shot("17_echo_hover")
	_release()
	await _frames(40)
	await _teleport(Vector2(352, 270))
	p = _p()
	p.attack.copy = "mini"
	p.in_special = true
	await _frames(3)
	p.in_special = false
	p.in_dir = 1
	await _frames(45)
	await _shot("18_echo_mini_tunnel")
	_release()

	# IX special weapons.
	Game.set_party(["ix", "echo"])
	main.start_stage("training")
	await _frames(10)
	await _teleport(Vector2(760, 270))
	p = _p()
	p.weapon_index = 1
	for i in 3:
		p.in_shoot = true
		await _frames(2)
		p.in_shoot = false
		await _frames(5)
	await _frames(4)
	await _shot("19_refraction_beam")
	await _frames(40)
	p.weapon_index = 4
	p.facing = -1
	p.in_shoot = true
	await _frames(2)
	p.in_shoot = false
	await _frames(10)
	await _shot("20_freeze_lance")
	await _frames(30)
	p.weapon_index = 6
	p.in_shoot = true
	await _frames(2)
	p.in_shoot = false
	await _frames(12)
	await _shot("21_pulse_ring")
	await _frames(30)
	p.weapon_index = 2
	p.facing = 1
	p.in_shoot = true
	await _frames(2)
	p.in_shoot = false
	await _frames(20)
	await _shot("22_gravity_wing")
	_release()

	# Prism Gecko stage: lasers, fake platforms (revealed by Vanguard HEAD), holograms.
	main.start_stage("prism_gecko")
	await _frames(10)
	await _teleport(Vector2(470, 270))
	await _frames(100)
	await _shot("30_laser_corridor")
	_wear("neutral")
	await _teleport(Vector2(990, 270))
	await _frames(10)
	await _shot("31_fake_platforms_hidden")
	_wear("ranger")
	await _frames(5)
	await _shot("32_fake_platforms_revealed")
	await _teleport(Vector2(1530, 270))
	await _frames(30)
	await _shot("33_hologram_platforms")

	# Boss.
	_wear("defense")
	await _teleport(Vector2(2300, 270))
	p = _p()
	p.in_dir = 1
	await _frames(90)
	_release()
	await _frames(40)
	await _shot("34_boss_intro")
	for i in 240:
		await _frames(1)
		_p().invuln_timer = 1.0
		if i % 40 == 0:
			_p().in_shoot = not _p().in_shoot
	await _shot("35_boss_fight")
	main.boss.take_damage(17)
	for i in 300:
		await _frames(1)
		_p().invuln_timer = 1.0
		if main.boss.state == 8:  # DECOY
			break
	await _frames(20)
	await _shot("36_boss_phase2")
	main.boss._invuln = 0.0
	main.boss.take_damage(99)
	await _frames(150)
	await _shot("37_mission_complete")

	# Phase 6 screens: options, and stage select mid-game (▲ changes, ◈ signal).
	main.show_options(main.show_title)
	await _frames(10)
	await _shot("40_options")
	for id in ["prism_gecko", "gravity_albatross", "solar_fennec", "cryo_narwhal", "pulse_cicada"]:
		Game.mark_cleared(id)
	Game.set_flag("mid_event")
	main.show_select()
	main._menu.selected = 5
	main._menu._refresh()
	await _frames(10)
	await _shot("41_stage_select_progress")
	main.start_stage("terra_pangolin")
	await _frames(10)
	_teleport(Vector2(109 * 16 + 8, 18 * 16))
	await _frames(40)
	await _shot("42_terra_maglev_open")
	# Phase 7 screens: gallery (armor / bosses / records) and key settings, from the title.
	main.show_title()
	await _frames(4)
	main.show_gallery("armor", 2)
	await _frames(12)
	await _shot("43_gallery_armor")
	main.show_gallery("bosses", 1)
	await _frames(12)
	await _shot("44_gallery_bosses")
	main.show_gallery("records", 0)
	await _frames(8)
	await _shot("45_gallery_records")
	main.show_keys(main.show_title)
	await _frames(8)
	await _shot("46_keys")
	get_tree().quit()


## Every stage: spawn, each checkpoint, then the boss (and hidden boss) fights.
func _gallery() -> void:
	Game.unlock_all()
	Game.set_party(["ix", "sable"])
	for s in main.stages:
		Game.data["cleared"] = []
		for other in main.stages:
			if other.id != s.id:
				Game.data["cleared"].append(other.id)
		Game.data["cleared"].append("hidden_eclipse")
		main.start_stage(s.id)
		await _frames(25)
		await _shot("%s_0_spawn" % s.id)
		var i := 1
		for cp in main.level.checkpoints:
			await _teleport(cp.global_position + Vector2(-20, -2))
			await _frames(20)
			await _shot("%s_%d_checkpoint" % [s.id, i])
			i += 1
		for kind in ["main", "hidden"]:
			if not main.level.has_arena(kind):
				continue
			if kind == "hidden":
				# Meet the hidden requirement: every stage cleared (+ Eclipse for Λ),
				# but not this hidden boss itself.
				var hid: String = s.get("hidden_id", "")
				Game.data["cleared"] = main.stages.map(func(st): return st.id)
				if hid == "fragment":
					Game.data["cleared"].append("hidden_eclipse")
				main.hud.hide_boss()
			var arena: Rect2 = main.level.arenas[kind].rect
			await _teleport(Vector2(arena.position.x + 48.0, arena.end.y - 2.0))
			main._on_boss_trigger(kind)
			await _frames(110)
			await _shot("%s_%s_boss_a" % [s.id, kind])
			for f in 200:
				await _frames(1)
				if f % 30 == 0:
					_p().in_shoot = not _p().in_shoot
			await _shot("%s_%s_boss_b" % [s.id, kind])
			_release()
			if main.boss != null and is_instance_valid(main.boss):
				main.boss.queue_free()
			main.boss = null
			main._in_boss = false
			await _frames(5)
	get_tree().quit()

