extends Node
## HD WORLD capture driver (tools only; main.gd loads it with load(), never preload, so
## exports do not carry it). Opens a normal window (create game/override.cfg first, see
## game/docs/HD_WORLD.md "Capture and compare"), saves PNGs and quits.
##
##   godot --path game -- --hdshots=/abs/out --view=2940x1846 [--hd-set=all|open|showcase|scroll|perf]
##
## Sets (default all but perf):
##   open      training stage, opening screen, the player standing          open.png
##   showcase  tools/hd/showcase.txt with the training theme: screen A (room) and
##             screen B (outside), each with a frozen tableau of the exemplar effects
##             (tap / mid / full buster shots, muzzle flash, charge aura, hit spark,
##             small explosion, HP / energy drops, walker, turret)    showcase_a.png, showcase_b.png
##   fx        tools/hd/fx_sheet.txt: a reference sheet over plain back wall, frozen:
##             explosion (size 14) at 7 points of its life, the big burst at 4, hit
##             sparks and the small spark burst at 4 each, walker frames + hit flash,
##             HP / energy drops, IX holding a full charge (aura)            fx_sheet.png
##             and holding a mid charge (cyan aura)                          fx_mid.png
##   scroll    training opening, the camera moved in 8 sub-unit steps (0.37 units
##             each): tile seams or bleeding show up as lines that come and go  scroll_0..7.png
##   perf      900 frames per scene (showcase A, training opening, the solar_fennec
##             and terra_pangolin boss fights) while IX runs, jumps and fires; stress
##             adds an explosion + spark every 6 frames and a drop every 30
##             (`--hd-natural`: none); vsync off. Wall avg/p50/p95/p99, cpu, the
##             physics / process monitors, draw calls and texture memory are printed
##             as "hdperf ..." and written to perf.txt. `--hd-nohalo` skips every
##             halo (to measure the additive fill), `--hd-scenes=a,b` picks scenes.
##             Run one scene per process: a second boss room after a first one does
##             not start (main keeps boss state), so the measurement stalls.
##             Measuring starts after the stage's HdPrewarm has finished (steady
##             state); the prewarm's own length is printed as "hdperf <scene> prewarm".
##             Needs a window: run headless it never finishes.
## `--hd-nohelp` hides the HUD's control help line (reference crops for docs/hd).
## Everything is paused before a frame is grabbed, so a tableau is the same in every run.

const PlayerShot = preload("res://scripts/combat/player_shot.gd")
const Explosion = preload("res://scripts/fx/explosion.gd")
const HitSpark = preload("res://scripts/fx/hit_spark.gd")
const Drop = preload("res://scripts/level/drop.gd")
const HdDraw = preload("res://scripts/hd/hd_draw.gd")
const SHOWCASE := "res://tools/hd/showcase.txt"
const FX_SHEET := "res://tools/hd/fx_sheet.txt"
const Walker = preload("res://scripts/enemies/walker.gd")

var out_dir := ""
var main: Node
var which := "all"
## perf: no injected explosions / sparks / drops (normal play), and the scenes to run.
var natural := false
var perf_scenes := ["showcase", "training", "boss_solar_fennec", "boss_terra_pangolin"]
## --hd-nohelp: hide the HUD's control help line in captures (clean reference crops).
var nohelp := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--hd-set="):
			which = a.trim_prefix("--hd-set=")
		if a == "--hd-bloom":
			_bloom.call_deferred()
		if a == "--hd-nohalo":
			HdDraw.halos = false
		if a == "--hd-natural":
			natural = true
		if a == "--hd-nohelp":
			nohelp = true
		if a.begins_with("--hd-scenes="):
			perf_scenes = Array(a.trim_prefix("--hd-scenes=").split(","))
	DirAccess.make_dir_recursive_absolute(out_dir)
	_run.call_deferred()


func _run() -> void:
	Game.unlock_all()
	Game.set_party(["ix"])
	Game.data["cleared"] = []
	if which in ["all", "open"]:
		await _open()
	if which in ["all", "showcase"]:
		await _showcase()
	if which in ["all", "fx"]:
		await _fx()
	if which in ["all", "scroll"]:
		await _scroll()
	if which == "perf":
		await _perf()
	get_tree().quit()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func _shot(shot_name: String) -> void:
	if nohelp and main.hud != null and main.hud.get("_help") != null:
		main.hud._help.visible = false
	RenderingServer.force_draw(false)
	var img := get_viewport().get_texture().get_image()
	img.save_png(out_dir.path_join(shot_name + ".png"))
	print("hdshots: ", shot_name, " ", img.get_size())


func _p():
	var p = main.player
	p.scripted = true
	p.god_mode = true
	return p


func _release() -> void:
	var p = _p()
	p.in_dir = 0
	p.in_jump = false
	p.in_shoot = false
	p.in_dash = false


func _place(pos: Vector2) -> void:
	_release()
	var p = _p()
	p.global_position = pos
	p.velocity = Vector2.ZERO
	p.reset_physics_interpolation()
	var cam: Camera2D = p.get_viewport().get_camera_2d()
	if cam != null:
		cam.reset_smoothing()
	await _frames(3)
	if cam != null:
		cam.reset_smoothing()
	await _frames(2)


func _start_showcase() -> void:
	main.stage = {"id": "training", "name": "HD SHOWCASE", "path": SHOWCASE}
	Game.clear_checkpoint()
	main.load_level()
	await _frames(40)


# --- sets -------------------------------------------------------------------------------

func _open() -> void:
	main.start_stage("training")
	await _frames(60)
	_p()
	await _frames(30)
	print("hdshots: open idle draw calls %d" % Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	get_tree().paused = true
	await _frames(1)
	_shot("open")
	get_tree().paused = false


func _showcase() -> void:
	await _start_showcase()
	var lv = main.level
	# Screen A: IX holding a full charge (aura) by the catwalk, effects frozen around.
	await _place(Vector2(5 * 16 + 8, 12 * 16))
	var p = _p()
	p.in_shoot = true
	await _frames(150)
	_tableau(lv, Vector2(5 * 16, 12 * 16))
	await _frames(1)
	get_tree().paused = true
	await _frames(1)
	_shot("showcase_a")
	get_tree().paused = false
	# Release: the full charge fires with its muzzle flash.
	p.in_shoot = false
	await _frames(2)
	get_tree().paused = true
	await _frames(1)
	_shot("showcase_a_fire")
	get_tree().paused = false
	await _frames(30)
	# Screen B: outside, by the kill-zone pit.
	await _place(Vector2(26 * 16 + 10, 12 * 16))
	p.in_shoot = true
	await _frames(70)
	_tableau(lv, Vector2(29 * 16, 12 * 16))
	await _frames(1)
	get_tree().paused = true
	await _frames(1)
	_shot("showcase_b")
	get_tree().paused = false
	_release()
	# A special weapon selected: the weapon bar and its emblem show in the HUD.
	if p.weapons.size() > 1:
		p.weapon_index = 1
		await _frames(4)
		get_tree().paused = true
		await _frames(1)
		_shot("showcase_hud_weapon")
		get_tree().paused = false
		p.weapon_index = 0


## Frozen effects to the right of `feet` (world): three buster levels in flight, a hit
## spark, a small and a mid explosion, both drops.
func _tableau(lv: Node, feet: Vector2) -> void:
	for i in 3:
		var s := PlayerShot.new()
		s.setup(i, 1)
		s.position = feet + Vector2(40 + i * 34, -22 - i * 4)
		s.velocity = Vector2.ZERO
		s.life = 99.0
		lv.add_child(s)
		s.set_physics_process(false)
	var spark := HitSpark.new()
	spark.position = feet + Vector2(150, -30)
	spark.normal = Vector2.LEFT
	spark.duration = 99.0
	spark._t = 0.05
	lv.add_child(spark)
	for spec in [[Vector2(178, -40), 5.0, 0.3], [Vector2(214, -34), 14.0, 0.25]]:
		var fx := Explosion.new()
		fx.position = feet + spec[0]
		fx.size = spec[1]
		fx.duration = 99.0
		fx._t = 99.0 * spec[2]
		lv.add_child(fx)
	for spec in [["hp", Vector2(92, -2)], ["energy", Vector2(106, -2)]]:
		var d := Drop.new()
		d.kind = spec[0]
		d.position = feet + spec[1]
		d.life = 99.0
		d._landed = true
		if lv.get("actors") != null:
			lv.actors.add_child(d)
		else:
			lv.add_child(d)


## World position of the screen's top-left corner (the effects are laid out on screen).
func _screen_origin() -> Vector2:
	return get_viewport().get_canvas_transform().affine_inverse() * Vector2.ZERO


func _fx() -> void:
	main.stage = {"id": "training", "name": "HD FX", "path": FX_SHEET}
	Game.clear_checkpoint()
	main.load_level()
	await _frames(40)
	var lv = main.level
	await _place(Vector2(3 * 16 + 8, 14 * 16))
	var p = _p()
	p.in_shoot = true
	await _frames(150)
	var o := _screen_origin()
	var nodes: Array[Node] = []
	# Row 1: explosion size 14 (enemy death) through its life.
	var ks := [0.03, 0.1, 0.2, 0.35, 0.5, 0.7, 0.88]
	for i in ks.size():
		nodes.append(_fx_burst(lv, o + Vector2(70 + i * 44, 36), 14.0, false, ks[i]))
	# Row 2: big burst (boss / player death) at four points.
	var kb := [0.05, 0.2, 0.45, 0.75]
	for i in kb.size():
		nodes.append(_fx_burst(lv, o + Vector2(92 + i * 76, 94), 30.0, true, kb[i]))
	# Row 3: hit sparks (enemy.gd) and the small burst (size 5, shot impacts).
	var kh := [0.05, 0.3, 0.55, 0.8]
	for i in kh.size():
		var sp := HitSpark.new()
		sp.position = o + Vector2(80 + i * 34, 152)
		sp.normal = Vector2.LEFT
		sp.duration = 99.0
		sp._t = 99.0 * kh[i]
		lv.add_child(sp)
		nodes.append(sp)
		nodes.append(_fx_burst(lv, o + Vector2(232 + i * 34, 152), 5.0, false, kh[i]))
	# Row 4 (on the floor): walker leg frames and its hit flash, the drops.
	var floor_y: float = 14 * 16
	for i in 4:
		var w := Walker.new()
		w.position = Vector2(o.x + 150 + i * 30, floor_y)
		lv.actors.add_child(w)
		w.set_physics_process(false)
		w._t = (i * 3) * TAU / 144.0  # leg frame 3i of 12
		w.flash = 0.2 if i == 3 else 0.0
		w.queue_redraw()
		nodes.append(w)
	for spec in [["hp", 290.0], ["energy", 312.0]]:
		var d := Drop.new()
		d.kind = spec[0]
		d.position = Vector2(o.x + spec[1], floor_y - 2.0)
		d.life = 99.0
		d._landed = true
		lv.actors.add_child(d)
		nodes.append(d)
	await _frames(1)
	get_tree().paused = true
	await _frames(1)
	_shot("fx_sheet")
	get_tree().paused = false
	for n in nodes:
		if is_instance_valid(n):
			n.queue_free()
	# Mid charge: release, then hold again just past the first charge level.
	p.in_shoot = false
	await _frames(20)
	p.in_shoot = true
	await _frames(55)
	get_tree().paused = true
	await _frames(1)
	_shot("fx_mid")
	get_tree().paused = false
	_release()


func _fx_burst(lv: Node, pos: Vector2, size: float, big: bool, k: float) -> Node:
	var fx := Explosion.new()
	fx.position = pos
	fx.size = size
	fx.big = big
	lv.add_child(fx)
	fx.duration = 99.0
	fx._t = 99.0 * k
	return fx


func _scroll() -> void:
	main.start_stage("training")
	await _frames(60)
	await _place(Vector2(12 * 16, 17 * 16))
	var cam: Camera2D = get_viewport().get_camera_2d()
	get_tree().paused = true
	for i in 8:
		cam.offset = Vector2(i * 0.37, -i * 0.21)
		cam.force_update_scroll()
		await get_tree().process_frame
		_shot("scroll_%d" % i)
	cam.offset = Vector2.ZERO
	get_tree().paused = false


## --hd-bloom: real bloom for comparison (2D HDR + WorldEnvironment glow).
func _bloom() -> void:
	get_viewport().use_hdr_2d = true
	var env := Environment.new()
	env.background_mode = Environment.BG_CANVAS
	env.glow_enabled = true
	env.glow_intensity = 0.8
	env.glow_bloom = 0.1
	env.glow_hdr_threshold = 0.9
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	var we := WorldEnvironment.new()
	we.environment = env
	main.add_child(we)
	print("hdshots: bloom on (use_hdr_2d, glow)")


## Boss room of `stage` with the fight started (every other stage counted as cleared so
## the boss is the stage's full version).
func _boss_room(stage: String) -> void:
	Game.data["cleared"] = []
	for other in main.stages:
		if other.id != stage:
			Game.data["cleared"].append(other.id)
	main.start_stage(stage)
	await _frames(30)
	var arena: Rect2 = main.level.arenas["main"].rect
	await _place(Vector2(arena.position.x + 48.0, arena.end.y - 2.0))
	main._on_boss_trigger("main")
	await _frames(110)


func _perf() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var lines: Array[String] = []
	for scene: String in perf_scenes:
		Game.data["cleared"] = []
		if scene == "showcase":
			await _start_showcase()
			await _place(Vector2(3 * 16 + 8, 12 * 16))
		elif scene.begins_with("boss_"):
			await _boss_room(scene.trim_prefix("boss_"))
		else:
			main.start_stage(scene)
			await _frames(40)
		var p = _p()
		var lv = main.level
		# Steady state: let the stage's HdPrewarm finish baking first (it bakes 3 ms per
		# frame right after the stage loads, during the READY banner); its length is
		# printed on its own line.
		var pw_frames := 0
		var pw_t0 := Time.get_ticks_usec()
		while is_instance_valid(lv.get_node_or_null("HdPrewarm")) and pw_frames < 6000:
			await get_tree().process_frame
			pw_frames += 1
		if pw_frames > 0:
			lines.append("hdperf %s prewarm frames=%d time=%.0fms" % [scene, pw_frames, (Time.get_ticks_usec() - pw_t0) / 1000.0])
			print(lines[-1])
		var times := PackedFloat32Array()
		var cpu := PackedFloat32Array()
		var calls := 0.0
		var phys := 0.0
		var proc := 0.0
		seed(1)
		var t_prev := Time.get_ticks_usec()
		for i in 900:
			p.in_dir = 1 if (i / 120) % 2 == 0 else -1
			p.in_shoot = i % 50 < 40
			p.in_jump = i % 90 < 10
			if i % 6 == 0 and not natural:
				var fx := Explosion.new()
				fx.position = p.global_position + Vector2(randf_range(-150, 150), randf_range(-120, -10))
				fx.size = [5.0, 9.0, 14.0, 22.0][i % 4]
				lv.add_child(fx)
				var sp := HitSpark.new()
				sp.position = fx.position + Vector2(8, 0)
				lv.add_child(sp)
			if i % 30 == 0 and not natural:
				var d := Drop.new()
				d.kind = "hp" if i % 60 == 0 else "energy"
				d.position = p.global_position + Vector2(randf_range(-80, 80), -60)
				lv.add_child(d)
			await get_tree().process_frame
			var t := Time.get_ticks_usec()
			await RenderingServer.frame_post_draw
			var t_drawn := Time.get_ticks_usec()
			if i >= 60:
				times.append((t - t_prev) / 1000.0)
				cpu.append((t_drawn - t) / 1000.0)
				calls += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
				phys += Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
				proc += Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
			t_prev = t
		_release()
		if main.boss != null and is_instance_valid(main.boss):
			main.boss.queue_free()
		main.boss = null
		main._in_boss = false
		var sorted := times.duplicate()
		sorted.sort()
		var total := 0.0
		for v in times:
			total += v
		var cs := cpu.duplicate()
		cs.sort()
		var ctot := 0.0
		for v in cpu:
			ctot += v
		# cpu = process start -> frame_post_draw (game logic + canvas render submission);
		# wall = frame to frame, the number that matters (vsync off is not always honoured
		# on macOS). phys / proc = the engine's physics / process step monitors (ms).
		# GPU timer queries read 0 on gl_compatibility.
		var line := "hdperf %s%s%s view=%s frames=%d | wall avg=%.2fms p50=%.2fms p95=%.2fms p99=%.2fms | cpu avg=%.2fms p95=%.2fms p99=%.2fms | phys=%.2fms proc=%.2fms | draw_calls avg=%.0f | vram_tex=%.1fMB" % [
				scene, " natural" if natural else " stress", "" if HdDraw.halos else " nohalo",
				str(Vector2i(get_window().size)), times.size(), total / times.size(), sorted[times.size() / 2],
				sorted[int(times.size() * 0.95)], sorted[int(times.size() * 0.99)], ctot / cpu.size(),
				cs[int(cs.size() * 0.95)], cs[int(cs.size() * 0.99)], phys / times.size(), proc / times.size(),
				calls / times.size(), Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1048576.0]
		print(line)
		lines.append(line)
	var f := FileAccess.open(out_dir.path_join("perf.txt"), FileAccess.WRITE)
	f.store_string("\n".join(lines) + "\n")
	f.close()

