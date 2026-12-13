extends Node
## HD WORLD capture driver (tools only; main.gd loads it with load(), never preload, so
## exports do not carry it). Opens a normal window (create game/override.cfg first, see
## game/docs/HD_WORLD.md "Capture and compare"), runs capture SETS, saves PNGs and quits.
##
##   godot --fixed-fps 60 --path game -- --hdshots=/abs/out --view=2940x1846 [--hd-set=all|perf|<set>[,<set>...]]
##
## This file is the shared PLUMBING (track T1a): argument parsing, set discovery, the
## frame / pause / grab helpers, crops, the HD portrait bake (save_portrait) and the perf
## stress driver. The sets themselves are files in tools/hd/shots/ (docs/hd/OWNERS.md
## "Capture sets"): every tools/hd/shots/<set>.gd is discovered, so a track adds its own
## set (tools/hd/shots/<track>.gd) without editing this file. A set script:
##
##   extends RefCounted
##   const IN_ALL := false        # run by --hd-set=all (default false when missing)
##   const ORDER := 100           # order inside "all" and in a comma list (default 100)
##   func run(hs: Node) -> void:  # hs = this node; await its helpers
##       hs.main.start_stage("training")
##       await hs.frames(60)
##       hs.grab("my_shot")       # paused grab, saved as <out>/my_shot.png
##
## Foundation sets (T1a): open, showcase, scroll (in "all"); stages and screens (the
## proof sets of docs/hd/OWNERS.md: every stage's opening screen, title, stage select,
## gallery, boss cut-in, boss room and HUD crops). `--hd-set=perf` is the stress /
## natural performance run below (900 frames per scene; `--hd-natural`, `--hd-nohalo`,
## `--hd-scenes=a,b`); `--hd-bloom` turns on real bloom for comparison.
##
## Determinism: run with `--fixed-fps 60` when comparing captures (process delta is then
## fixed); every set starts from seed(1) and grabs are taken paused, so the same build
## gives the same PNGs run after run (docs/hd/OWNERS.md "Proof").

const PlayerShot = preload("res://scripts/combat/player_shot.gd")
const Explosion = preload("res://scripts/fx/explosion.gd")
const HitSpark = preload("res://scripts/fx/hit_spark.gd")
const Drop = preload("res://scripts/level/drop.gd")
const HdDraw = preload("res://scripts/hd/hd_draw.gd")
const SHOWCASE := "res://tools/hd/showcase.txt"
const SETS_DIR := "res://tools/hd/shots/"
## HD portrait (docs/hd/OWNERS.md "HD portrait"): the 80 x 56-unit window of today's
## portraits at 16 px per unit, the boss origin 40 units from the left, 32 from the top.
const PORTRAIT_UNITS := Vector2(80, 56)
const PORTRAIT_ORIGIN := Vector2(40, 32)
const PORTRAIT_DENSITY := 16.0

var out_dir := ""
var main: Node
var which := "all"
## perf: no injected explosions / sparks / drops (normal play), and the scenes to run.
var natural := false
var perf_scenes := ["showcase", "training", "boss_solar_fennec", "boss_terra_pangolin"]
## --hd-write-portraits: save_portrait() also writes res://art/portraits/<id>.png.
var write_portraits := false
## Set name -> script, from SETS_DIR.
var sets := {}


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
		if a.begins_with("--hd-scenes="):
			perf_scenes = Array(a.trim_prefix("--hd-scenes=").split(","))
		if a == "--hd-write-portraits":
			write_portraits = true
	DirAccess.make_dir_recursive_absolute(out_dir)
	sets = discover_sets()
	_run.call_deferred()


## Every capture set file in SETS_DIR: name (file name without .gd) -> script.
static func discover_sets() -> Dictionary:
	var out := {}
	for f in ResourceLoader.list_directory(SETS_DIR):
		if f.ends_with(".gd"):
			var scr: GDScript = load(SETS_DIR + f)
			if scr != null:
				out[f.get_basename()] = scr
	return out


static func _const(scr: GDScript, key: String, fallback):
	return scr.get_script_constant_map().get(key, fallback)


## The sets a --hd-set value names ("all" = every set with IN_ALL, may be part of a
## comma list), in ORDER (then name) order.
func selected_sets(value: String) -> Array:
	var names := []
	for n in value.split(","):
		if n == "all":
			for k in sets:
				if _const(sets[k], "IN_ALL", false) and not names.has(k):
					names.append(k)
		elif sets.has(n):
			if not names.has(n):
				names.append(n)
		else:
			push_error("hdshots: no capture set '%s' in %s (have %s)" % [n, SETS_DIR, ", ".join(sets.keys())])
	names.sort_custom(func(a: String, b: String) -> bool:
		var oa: int = _const(sets[a], "ORDER", 100)
		var ob: int = _const(sets[b], "ORDER", 100)
		return oa < ob or (oa == ob and a < b))
	return names


func _run() -> void:
	Game.unlock_all()
	Game.set_party(["ix"])
	Game.data["cleared"] = []
	if which == "perf":
		await _perf()
	else:
		for n in selected_sets(which):
			print("hdshots: set ", n)
			seed(1)
			get_tree().paused = false
			Game.data["cleared"] = []
			await sets[n].new().run(self)
	get_tree().quit()


# --- helpers for capture sets ------------------------------------------------------------

func frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


## Grabs the window as it is now into <out>/<shot_name>.png; returns the image.
func shot(shot_name: String) -> Image:
	RenderingServer.force_draw(false)
	var img := get_viewport().get_texture().get_image()
	img.save_png(out_dir.path_join(shot_name + ".png"))
	print("hdshots: ", shot_name, " ", img.get_size())
	return img


## Pauses the tree, grabs, resumes: the usual frozen grab of a set.
func grab(shot_name: String) -> Image:
	get_tree().paused = true
	await frames(1)
	var img := shot(shot_name)
	get_tree().paused = false
	return img


## Saves the region `px` (window pixels) of `img` as <out>/<crop_name>.png.
func crop(img: Image, crop_name: String, px: Rect2i) -> void:
	var r := px.intersection(Rect2i(Vector2i.ZERO, img.get_size()))
	img.get_region(r).save_png(out_dir.path_join(crop_name + ".png"))


## Window pixels of a rect in canvas (design view) units, e.g. a HUD corner.
func view_px(units: Rect2) -> Rect2i:
	var xf := get_viewport().get_stretch_transform()
	var a := xf * units.position
	var b := xf * units.end
	return Rect2i(Vector2i(a.round()), Vector2i((b - a).round()))


func p():
	var pl = main.player
	pl.scripted = true
	pl.god_mode = true
	return pl


func release() -> void:
	var pl = p()
	pl.in_dir = 0
	pl.in_jump = false
	pl.in_shoot = false
	pl.in_dash = false


func place(pos: Vector2) -> void:
	release()
	var pl = p()
	pl.global_position = pos
	pl.velocity = Vector2.ZERO
	pl.reset_physics_interpolation()
	var cam: Camera2D = pl.get_viewport().get_camera_2d()
	if cam != null:
		cam.reset_smoothing()
	await frames(3)
	if cam != null:
		cam.reset_smoothing()
	await frames(2)


func start_showcase() -> void:
	main.stage = {"id": "training", "name": "HD SHOWCASE", "path": SHOWCASE}
	Game.clear_checkpoint()
	main.load_level()
	await frames(40)


## Boss room of `stage` with the fight started (every other stage counted as cleared so
## the boss is the stage's full version). `wait` frames after the trigger (110: the
## intro is over and the cut-in gone). The boss's own random generator is seeded so the
## room looks the same in every run.
func boss_room(stage: String, wait := 110) -> void:
	Game.data["cleared"] = []
	for other in main.stages:
		if other.id != stage:
			Game.data["cleared"].append(other.id)
	main.start_stage(stage)
	await frames(30)
	var arena: Rect2 = main.level.arenas["main"].rect
	await place(Vector2(arena.position.x + 48.0, arena.end.y - 2.0))
	main._on_boss_trigger("main")
	if main.boss != null and main.boss.get("_rng") is RandomNumberGenerator:
		main.boss._rng.seed = 1
	await frames(wait)


## HD portrait of `node` (docs/hd/OWNERS.md "HD portrait"): the PORTRAIT_UNITS window
## with the node's origin at PORTRAIT_ORIGIN, rendered at PORTRAIT_DENSITY px per unit
## through a temporary zoomed camera (runtime vector art stays sharp; tiles are behind
## it anyway), HUD, player and cut-in hidden, mirrored when `mirror` (bosses face left
## toward the player; portraits face right), opaque. Always saved as
## <out>/portraits/<id>.png; with --hd-write-portraits also as res://art/portraits/<id>.png
## with a mipmapped .import (then run `godot --headless --path game --import`). Needs a
## window at least 1280 x 896 pixels (--view=2940x1846).
func save_portrait(id: String, node: Node2D, mirror := true) -> Image:
	var vp := get_viewport()
	var px := Vector2i(PORTRAIT_UNITS * PORTRAIT_DENSITY)
	var win := Vector2i(vp.get_texture().get_size())
	if win.x < px.x or win.y < px.y:
		push_error("hdshots: save_portrait needs a window of at least %s (have %s): use --view=2940x1846" % [px, win])
		return null
	var hidden := []
	for n in [main.hud, main.player]:
		if n != null and n.visible:
			n.visible = false
			hidden.append(n)
	for c in main.get_children():
		if c is CanvasLayer and c.get_script() == main.BossCutin and c.visible:
			c.visible = false
			hidden.append(c)
	var prev := vp.get_camera_2d()
	var cam := Camera2D.new()
	var scale := vp.get_stretch_transform().get_scale().x
	cam.zoom = Vector2.ONE * (PORTRAIT_DENSITY / scale)
	node.get_parent().add_child(cam)
	cam.global_position = node.global_position - PORTRAIT_ORIGIN + PORTRAIT_UNITS * 0.5
	cam.make_current()
	cam.reset_smoothing()
	var was_paused := get_tree().paused
	get_tree().paused = true
	await get_tree().process_frame
	await get_tree().process_frame
	RenderingServer.force_draw(false)
	var img := vp.get_texture().get_image()
	img.convert(Image.FORMAT_RGBA8)
	var crop_img := img.get_region(Rect2i((win - px) / 2, px))
	if mirror:
		crop_img.flip_x()
	var opaque := Image.create(px.x, px.y, false, Image.FORMAT_RGBA8)
	opaque.fill(Color.BLACK)
	opaque.blend_rect(crop_img, Rect2i(Vector2i.ZERO, px), Vector2i.ZERO)
	get_tree().paused = was_paused
	if prev != null:
		prev.make_current()
	cam.queue_free()
	for n in hidden:
		n.visible = true
	DirAccess.make_dir_recursive_absolute(out_dir.path_join("portraits"))
	opaque.save_png(out_dir.path_join("portraits").path_join(id + ".png"))
	print("hdshots: portrait ", id, " ", opaque.get_size())
	if write_portraits:
		load("res://tools/hd/atlas.gd").save(opaque, "res://art/portraits/%s.png" % id)
	return opaque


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


# --- perf (shared stress driver) ---------------------------------------------------------

## 900 frames per scene (showcase A, training opening, the solar_fennec and
## terra_pangolin boss fights) while IX runs, jumps and fires; stress adds an explosion +
## spark every 6 frames and a drop every 30 (`--hd-natural`: none); vsync off. Wall
## avg/p50/p95/p99, cpu, the physics / process monitors, draw calls and texture memory
## are printed as "hdperf ..." and written to perf.txt. `--hd-nohalo` skips every halo
## (to measure the additive fill), `--hd-scenes=a,b` picks scenes. Run one scene per
## process: a second boss room after a first one does not start (main keeps boss state),
## so the measurement stalls.
func _perf() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var lines: Array[String] = []
	for scene: String in perf_scenes:
		Game.data["cleared"] = []
		if scene == "showcase":
			await start_showcase()
			await place(Vector2(3 * 16 + 8, 12 * 16))
		elif scene.begins_with("boss_"):
			await boss_room(scene.trim_prefix("boss_"))
		else:
			main.start_stage(scene)
			await frames(40)
		var pl = p()
		var lv = main.level
		var times := PackedFloat32Array()
		var cpu := PackedFloat32Array()
		var calls := 0.0
		var phys := 0.0
		var proc := 0.0
		seed(1)
		var t_prev := Time.get_ticks_usec()
		for i in 900:
			pl.in_dir = 1 if (i / 120) % 2 == 0 else -1
			pl.in_shoot = i % 50 < 40
			pl.in_jump = i % 90 < 10
			if i % 6 == 0 and not natural:
				var fx := Explosion.new()
				fx.position = pl.global_position + Vector2(randf_range(-150, 150), randf_range(-120, -10))
				fx.size = [5.0, 9.0, 14.0, 22.0][i % 4]
				lv.add_child(fx)
				var sp := HitSpark.new()
				sp.position = fx.position + Vector2(8, 0)
				lv.add_child(sp)
			if i % 30 == 0 and not natural:
				var d := Drop.new()
				d.kind = "hp" if i % 60 == 0 else "energy"
				d.position = pl.global_position + Vector2(randf_range(-80, 80), -60)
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
		release()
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
