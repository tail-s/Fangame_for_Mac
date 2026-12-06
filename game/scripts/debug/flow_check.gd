extends Node
## Game-flow and performance checks that need main.gd (autoload names such as
## `Game` / `Audio` only compile in a normal run, not in `-s` test scripts).
##   godot --headless --fixed-fps 60 --path game -- --flowcheck
##   godot --headless --fixed-fps 60 --path game -- --perfcheck
## Prints PASS / FAIL lines and quits with code 1 on any failure.

const Level = preload("res://scripts/level/level.gd")

var main: Node
var perf := false

var _pass := 0
var _fail := 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	if perf:
		await _perf_all()
	else:
		await _check_alt_tiles()
		await _check_requirements()
		await _check_options()
		await _check_select()
		await _check_stage_start()
		await _check_shake()
		await _check_pause_options()
		await _check_boss_music()
		await _check_keys()
		await _check_armor_swap()
		await _check_gallery()
		await _check_records()
		await _check_feel()
		await _check_display()
	print("%d passed, %d failed" % [_pass, _fail])
	get_tree().quit(1 if _fail > 0 else 0)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


## Waits `n` drawn (process) frames: for checks of things read in _process.
func _drawn_frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _check(ok: bool, label: String) -> void:
	if ok:
		_pass += 1
		print("  PASS  " + label)
	else:
		_fail += 1
		print("  FAIL  " + label)


# --- cross-stage changes (GDD §5-4) -----------------------------------------------

const ALT_MAP := """; @id alt_test
; @alt T cleared:alpha g .
; @alt M cleared:alpha . m
; @change cleared:alpha 전력 복구
; @change cleared:beta 다른 변화
#..........
#P..T..M...
###########
"""


func _check_alt_tiles() -> void:
	var before := Level.new()
	add_child(before)
	before.load_from_text(ALT_MAP)
	_check(before.cell(4, 1) == "g" and before.cell(7, 1) == "." and before.is_solid(4, 1),
			"@alt before: gate is solid, no mover")
	_check(before.active_changes.is_empty(), "@change before: no active change")
	var after := Level.new()
	after.condition = func(req: String) -> bool: return req == "cleared:alpha"
	add_child(after)
	after.load_from_text(ALT_MAP)
	_check(after.cell(4, 1) == "." and after.cell(7, 1) == "m" and not after.is_solid(4, 1),
			"@alt after: gate open, mover placed")
	_check(after.active_changes == ["전력 복구"], "@change after: only the met change is active")
	_check(before.meta.alts.size() == 2 and before.meta.changes.size() == 2,
			"repeatable @alt / @change lines are all kept")
	before.queue_free()
	after.queue_free()
	await _frames(1)


func _check_requirements() -> void:
	Game.new_game()
	_check(not main.requirement_met("cleared:prism_gecko"), "cleared:<id> unmet on a new game")
	Game.mark_cleared("prism_gecko")
	_check(main.requirement_met("cleared:prism_gecko"), "cleared:<id> met after the clear")
	_check(main.requirement_met("cleared:prism_gecko+bosses:1"), "cleared + bosses combine")
	_check(not main.requirement_met("cleared:prism_gecko+bosses:2"), "combined requirement needs both")
	_check(main._requirement_text("cleared:pulse_cicada").contains("PULSE CICADA"),
			"requirement text names the stage")
	Game.new_game()


# --- options -------------------------------------------------------------------------

func _check_options() -> void:
	Game.settings = Game.default_settings()
	_check(Game.settings.music == 0, "music is off by default")
	Game.settings.music = 7
	main.show_title()
	await _frames(3)
	var ids: Array = main._menu.items.map(func(it): return it.id)
	_check(ids.has("options"), "title menu has OPTIONS")
	_check(Audio.current_track == "title", "title music starts")
	main.show_options(main.show_title)
	await _frames(3)
	_check(main._menu.items.size() == 11 and main._menu._compact(), "options menu: 11 rows, compact layout")
	main._on_option_adjust("window", 1)
	var w2: String = Game.settings.window
	main._on_option_adjust("window", -1)
	_check(w2 == "large" and Game.settings.window == "fit", "window size option cycles fit -> large -> fit")
	main._on_option_adjust("music", -1)
	main._on_option_adjust("difficulty", 1)
	main._on_option_adjust("shake", 1)
	_check(Game.settings.music == 6 and Game.settings.difficulty == "hard" and not Game.settings.shake,
			"← → change music / difficulty / shake")
	_check(main._menu.items[0].text.contains("■■■■■■□□□□"), "music row shows the new value")
	_check(is_equal_approx(Game.damage_taken_mult(), 1.5), "hard = damage taken x1.5")
	for i in 5:
		main._on_option_adjust("music", -1)
	main._on_option_adjust("music", -1)
	_check(Game.settings.music == 0, "volume clamps at 0")
	main._on_option_adjust("difficulty", 1)
	_check(Game.settings.difficulty == "hard", "difficulty clamps at hard")
	# Real key input on the menu: ↓ moves the cursor, → adjusts the selected row. The
	# menu reads keys in _process, so these steps count drawn frames: a windowed run
	# without --fixed-fps can fit several physics frames into one drawn frame (seen at
	# start-up), and the menu also ignores its first frames.
	main._menu.selected = 0
	await _drawn_frames(main._menu._guard + 1)
	Input.action_press("move_down")
	await _drawn_frames(2)
	Input.action_release("move_down")
	await _drawn_frames(2)
	_check(main._menu.selected == 1, "↓ moves the options cursor")
	var sfx_before: int = Game.settings.sfx
	Input.action_press("move_right")
	await _drawn_frames(2)
	Input.action_release("move_right")
	await _drawn_frames(2)
	_check(Game.settings.sfx == mini(sfx_before + 1, 10), "→ raises the selected volume")
	main._on_option_choice("controls", main.show_title)
	await _frames(2)
	_check(main._menu.title == "CONTROLS" and main._menu.items.size() >= 8, "controls page lists the keys")
	Game.settings = Game.default_settings()


func _check_select() -> void:
	Game.new_game()
	main.show_select()
	await _frames(3)
	var m = main._menu
	_check(m.items.size() == main.stages.size() + 2 and m._compact(), "stage select uses the compact list")
	m.selected = m.items.size() - 1
	m._refresh()
	var last_row: Label = m._rows[m.items.size() - 1][0]
	_check(last_row.visible and last_row.position.y + 12.0 < 196.0, "last row scrolls into view above the footer")
	_check(not m._rows[0][0].visible, "first row scrolls out of view")
	var final_row = m.items.filter(func(it): return it.text.begins_with("EDEN CORE"))
	_check(final_row.size() == 1 and final_row[0].id == "locked" and final_row[0].text.contains("LOCKED"),
			"final stage is locked on a new game")
	var terra = m.items.filter(func(it): return it.id == "terra_pangolin")
	_check(terra.size() == 1 and terra[0].text.contains("◈") and terra[0].note.contains("약함"),
			"hidden-route stage shows a weak unknown signal")
	for id in ["prism_gecko", "gravity_albatross", "solar_fennec"]:
		Game.mark_cleared(id)
	Game.set_flag("mid_event")
	main.show_select()
	await _frames(3)
	terra = main._menu.items.filter(func(it): return it.id == "terra_pangolin")
	_check(terra[0].note.contains("감지"), "3 bosses: the unknown signal is detected")
	# Every stage with @change lines shows ▲ exactly when one of them is met.
	var ok := true
	for s in main.stages:
		var row = main._menu.items.filter(func(it): return it.id == s.id)
		if row.is_empty():
			continue
		var marked: bool = row[0].text.contains("▲")
		if marked != not Level.changes_met(s, main.requirement_met).is_empty():
			ok = false
	_check(ok, "▲ environment-change mark matches the met @change lines")
	Game.new_game()


func _check_stage_start() -> void:
	Game.new_game()
	Game.settings.difficulty = "easy"
	main.start_stage("training")
	await _frames(5)
	_check(main.level != null and main.player != null, "training stage loads")
	_check(main.hud._msg.text == "READY", "READY banner on stage start")
	_check(is_equal_approx(main.player.damage_taken_mult, 0.5), "easy difficulty reaches the player")
	_check(Audio.current_track == "training", "stage music starts")
	var hp: int = main.player.hp
	main.player.take_damage(4, main.player.global_position.x + 10)
	_check(main.player.hp == hp - 2, "easy: a 4-damage hit takes 2 HP")
	await get_tree().create_timer(1.3).timeout
	_check(main.hud._msg.text == "", "READY banner clears")
	Game.settings = Game.default_settings()
	Game._refresh()


func _check_shake() -> void:
	main.start_stage("training")
	await _frames(3)
	Game.settings.shake = true
	main.shake(4.0, 0.4)
	var moved := false
	for i in 10:
		await get_tree().process_frame
		if main._cam.offset != Vector2.ZERO:
			moved = true
	_check(moved, "screen shake moves the camera")
	await get_tree().create_timer(0.5).timeout
	_check(main._cam.offset == Vector2.ZERO, "shake settles back to zero")
	Game.settings.shake = false
	main.shake(4.0, 0.4)
	moved = false
	for i in 10:
		await get_tree().process_frame
		if main._cam.offset != Vector2.ZERO:
			moved = true
	_check(not moved, "shake off: camera stays still")
	Game.settings = Game.default_settings()


func _check_pause_options() -> void:
	main.start_stage("training")
	await _frames(3)
	main._open_pause()
	await _frames(2)
	_check(get_tree().paused and main._menu.items.any(func(it): return it.id == "options"),
			"pause menu has OPTIONS")
	main._on_pause_choice("options")
	await _frames(2)
	_check(main._menu.title == "OPTIONS" and get_tree().paused, "options open over the paused stage")
	main._menu.cancelled.emit()
	await _frames(2)
	_check(main._menu != null and main._menu.title == "PAUSE", "Esc in options returns to pause")
	main._resume()
	await _frames(2)
	_check(not get_tree().paused, "resume unpauses")
	main.show_title()
	await _frames(2)


func _check_boss_music() -> void:
	Game.new_game()
	main.start_stage("prism_gecko")
	await _frames(5)
	_check(Audio.current_track == "prism_gecko", "stage track plays")
	main._on_boss_trigger("main")
	await _frames(2)
	_check(Audio.current_track == "boss_intro", "boss intro sting on the boss door")
	var t := 0.0
	while t < 4.0 and Audio.current_track != "boss":
		await get_tree().process_frame
		t += get_process_delta_time()
	_check(Audio.current_track == "boss", "boss track follows the intro sting")
	main.show_title()
	await _frames(2)


# --- key settings / armor swap (phase 7) ------------------------------------------------

const InputSetup = preload("res://scripts/core/input_setup.gd")


func _check_keys() -> void:
	Game.settings = Game.default_settings()
	Game.apply_settings()
	_check(InputSetup.key_of("jump") == KEY_Z, "jump starts on Z")
	main.assign_key("jump", KEY_K)
	_check(InputSetup.key_of("jump") == KEY_K, "jump rebound to K")
	var dash_keys := InputMap.action_get_events("dash").filter(func(e): return e is InputEventKey).map(func(e): return e.physical_keycode)
	_check(dash_keys == [KEY_Z], "dash (which used K) takes jump's old key Z")
	main.show_keys(main.show_title)
	await _frames(2)
	_check(main._menu.title == "KEYS" and main._menu.items[4].text.contains("K"), "key page shows the new key")
	Game.set_setting("keys", {})
	_check(InputSetup.key_of("jump") == KEY_Z and InputSetup.key_label("dash").contains("Shift"), "reset restores the default keys")
	main.show_title()
	await _frames(2)


func _check_armor_swap() -> void:
	Game.new_game()
	main.start_stage("training")
	await _frames(5)
	main.player.core = 100.0
	_check(not main._try_armor_swap(), "no armor swap with only the basic armor")
	Game.unlock_all()
	main.player.core = 100.0
	_check(main._try_armor_swap() and Game.armor() == "brave" and main.player.armor == "brave",
			"armor swap wears the next unlocked armor in battle")
	_check(is_equal_approx(main.player.core, 100.0 - main.SWAP_COST), "armor swap costs core gauge")
	main.player.core = 100.0
	_check(not main._try_armor_swap(), "armor swap has a cooldown")
	main._swap_cd = 0.0
	_check(main._try_armor_swap() and Game.armor() == "boost", "after the cooldown the next armor goes on")
	main._swap_cd = 0.0
	main.player.core = 0.0
	_check(not main._try_armor_swap(), "no swap without core gauge")
	Game.new_game()
	main.show_title()
	await _frames(2)


func _check_gallery() -> void:
	Game.new_game()
	Game.unlock("brave_1")
	Game.unlock("brave_2")
	Game.mark_cleared("prism_gecko")
	main.show_gallery()
	await _frames(3)
	var m = main._menu
	_check(m.title == "GALLERY" and m.items.size() == 6 and m.layout == "split", "gallery armor tab: 6 armors")
	_check(m.items[1].text == "블레이브 아머" and m.items[2].text.begins_with("???"), "unlocked armor named, locked armor hidden")
	_check(main._capsule_stage("brave_1") == "PRISM GECKO" and main._capsule_stage("ranger_2") == "GRAVITY ALBATROSS",
			"capsule hints name the right stages")
	m.adjusted.emit("x", 1)
	await _frames(3)
	m = main._menu
	var names: Array = m.items.map(func(it): return it.text)
	_check(m.items.size() == 9 and names.has("PRISM GECKO") and names.count("???") == 6 and names.count("◈ ???") == 2,
			"bosses tab: 7 bosses + 2 hidden, only defeated ones named")
	m.adjusted.emit("x", 1)
	await _frames(3)
	_check(main._menu.items.size() == 8 and main._menu.items[0].text.contains("1 /"), "records tab counts progress")
	main._menu.cancelled.emit()
	await _frames(2)
	_check(main._menu != null and main._menu.title == "REBIRTH PROTOCOL", "Esc leaves the gallery to the title")
	Game.new_game()


func _check_records() -> void:
	Game.new_game()
	main.start_stage("training")
	await _frames(5)
	main._stage_time = 42.5
	main._finish_stage("STAGE CLEAR")
	var r := Game.record("training")
	_check(is_equal_approx(r.get("best", 0.0), 42.5) and r.get("nodmg", false), "clear stores best time and no-damage star")
	_check(main._record_text("training") == "최고 0:42.50  ★", "record text for stage select")
	_check(not Game.record_clear("training", 50.0, false) and is_equal_approx(Game.record("training").best, 42.5)
			and Game.record("training").nodmg, "slower clear keeps the best time and the star")
	_check(Game.record_clear("training", 30.0, false), "faster clear is a new best")
	await get_tree().create_timer(main.CLEAR_DELAY + 0.3).timeout
	main.show_title()
	await _frames(2)
	Game.new_game()


func _check_feel() -> void:
	Game.new_game()
	main.start_stage("training")
	await _frames(5)
	main.force_hitstop = true
	main.hitstop(0.08)
	_check(is_equal_approx(Engine.time_scale, 0.05), "hit-stop slows game time")
	# Hit-stop is measured in real time; with --fixed-fps frames are much faster.
	var until := Time.get_ticks_msec() + 200
	while Time.get_ticks_msec() < until:
		await get_tree().process_frame
	await get_tree().process_frame
	_check(is_equal_approx(Engine.time_scale, 1.0), "hit-stop ends on its own (real time)")
	main.force_hitstop = false
	main.player.facing = 1
	for i in 40:
		await get_tree().process_frame
	_check(main._cam.position.x > 4.0, "camera leads ahead of the facing direction")
	main.show_title()
	await _frames(2)
	_check(is_equal_approx(Engine.time_scale, 1.0), "leaving the stage resets the time scale")


# --- performance ------------------------------------------------------------------------

## Runs every stage for 10 s with the player running right, jumping and
## shooting, and reports the average / worst wall time per frame.
func _perf_all() -> void:
	Game.unlock_all()
	var worst_all := 0.0
	for s in main.stages:
		main.start_stage(s.id)
		await _frames(30)
		var p = main.player
		p.god_mode = true
		var worst := 0.0
		var total := 0.0
		var nodes := 0
		var calls := 0
		for i in 600:
			Input.action_press("move_right")
			if i % 40 == 0:
				Input.action_press("jump")
			elif i % 40 == 20:
				Input.action_release("jump")
			if i % 12 == 0:
				Input.action_press("shoot")
			elif i % 12 == 6:
				Input.action_release("shoot")
			# With --fixed-fps the engine never sleeps, so wall time per frame is
			# the real cost of a frame (physics + process + drawing).
			var t0 := Time.get_ticks_usec()
			await get_tree().physics_frame
			var ms := (Time.get_ticks_usec() - t0) / 1000.0
			worst = maxf(worst, ms)
			total += ms
			nodes = maxi(nodes, int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)))
			calls = maxi(calls, int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
		for a in ["move_right", "jump", "shoot"]:
			Input.action_release(a)
		# Draw calls are 0 under --headless (nothing is rendered).
		print("  %-20s avg %5.2f ms  worst %5.2f ms  nodes %d  draw calls %d" % [s.id, total / 600.0,
				worst, nodes, calls])
		worst_all = maxf(worst_all, worst)
		_check(total / 600.0 < 8.0, "%s: average frame cost under 8 ms" % s.id)
	main.show_title()
	await _frames(2)
	print("  worst frame over all stages: %.2f ms" % worst_all)


# --- display (phase 17): live view, fullscreen default, boss-room camera lock -----------

func _cam_limits(cam: Camera2D) -> Rect2:
	return Rect2(cam.limit_left, cam.limit_top, cam.limit_right - cam.limit_left, cam.limit_bottom - cam.limit_top)


func _check_display() -> void:
	var win := get_tree().root
	var design := Vector2(Game.GAME_SIZE)
	if Game.view_arg == Vector2i.ZERO:
		_check(Game.view_size() == design and Game.frame_offset() == Vector2.ZERO
				and Game.cover_rect() == Rect2(Vector2.ZERO, design),
				"automated runs see the 384x216 design frame")
	else:
		_check(Game.view_size().x >= design.x and Game.view_size().y >= design.y,
				"--view: the view covers the 384x216 design frame")
	_check(Game.view_extra() == Game.view_size() - design
			and Game.cover_rect(2.0) == Rect2(-Game.frame_offset(), Game.view_size()).grow(2.0),
			"view helpers agree with view_size()")

	# Settings: fullscreen by default; a file from before this phase is migrated once.
	var d: Dictionary = Game.default_settings()
	_check(d.fullscreen and d.window == Game.WINDOW_DEFAULT and Game.WINDOW_PRESETS.has(d.window),
			"fullscreen is the default, windowed preset fills the screen")
	var path := OS.get_temp_dir().path_join("rebirth_flowcheck_%d.cfg" % OS.get_process_id())
	var cfg := ConfigFile.new()
	cfg.set_value("options", "fullscreen", false)
	cfg.set_value("options", "window", "1080p")
	cfg.set_value("options", "music", 4)
	cfg.save(path)
	var keep_path: String = Game.settings_path
	Game.settings_path = path
	Game.save_enabled = true
	Game.load_settings()
	var migrated: bool = Game.settings.fullscreen and Game.settings.window == Game.WINDOW_DEFAULT and Game.settings.music == 4
	Game.set_setting("fullscreen", false)
	Game.settings = Game.default_settings()
	Game.load_settings()
	_check(migrated and not Game.settings.fullscreen,
			"old settings file switches to fullscreen once; a later choice sticks")
	Game.save_enabled = false
	Game.settings_path = keep_path
	DirAccess.remove_absolute(path)
	Game.settings = Game.default_settings()
	Game.apply_settings()

	# Title: no camera, the design frame is centred in the view at 1:1.
	main.show_title()
	await _frames(2)
	var ct: Transform2D = win.canvas_transform
	_check(ct.get_scale().is_equal_approx(Vector2.ONE) and ct.origin == Game.frame_offset(),
			"title: world drawn 1:1, design frame centred")

	# Every boss lock rect is one view, inside its map, for 16:9, 16:10 and wide views.
	var locks_ok := true
	for st in main.stages:
		var lv := Level.new()
		add_child(lv)
		lv.load_from_file(st.path)
		var map := Rect2(Vector2.ZERO, lv.pixel_size())
		for kind in ["main", "hidden"]:
			if not lv.has_arena(kind):
				continue
			if lv.arena_camera(kind, design) != lv.arenas[kind].camera:
				locks_ok = false
			for view in [design, Vector2(384, 241), Vector2(389, 216), Vector2(516, 216)]:
				var r: Rect2 = lv.arena_camera(kind, view)
				var room: Rect2 = lv.arenas[kind].rect
				if (r.size != view or not map.encloses(r) or not r.grow(1.0).encloses(room)
						or r.end.y < room.end.y + 32.0 or r.position != r.position.floor()):
					locks_ok = false
		lv.queue_free()
	_check(locks_ok, "boss lock rects: one view, inside the map, the whole arena in sight, floor 2+ tiles up")

	# Stage camera: zoom 1; the boss lock keeps the arena floor two tiles above the bottom.
	Game.new_game()
	main.start_stage("prism_gecko")
	await _frames(5)
	var cam: Camera2D = main._cam
	_check(cam.zoom == Vector2.ONE and _cam_limits(cam) == Rect2(Vector2.ZERO, main.level.pixel_size()),
			"stage camera: zoom 1, limits = the map")
	main._on_boss_trigger("main")
	await _frames(2)
	var arena: Rect2 = main.level.arenas.main.rect
	var lock := _cam_limits(cam)
	# At least two tiles: a tall view near the map top is pushed down to stay inside the map.
	_check(lock.size == Game.view_size() and lock.end.y >= arena.end.y + 32.0
			and Rect2(Vector2.ZERO, main.level.pixel_size()).encloses(lock)
			and is_equal_approx(lock.get_center().x, arena.get_center().x),
			"boss lock: one view inside the map, arena centred, floor 2+ tiles above the bottom edge")
	if DisplayServer.get_name() == "headless":
		# Simulated window changes (the headless root is just a size).
		var keep_size := win.size
		var keep_aspect := win.content_scale_aspect
		var start_view: Vector2 = Game.view_size()
		var seen := [0]
		var count := func() -> void: seen[0] += 1
		Game.view_changed.connect(count)
		win.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
		win.size = Vector2i(2940, 1846)
		await _frames(2)
		_check(Game.view_size() == Vector2(384, 241) and Game.frame_offset() == Vector2(0, 12)
				and (seen[0] > 0 or start_view == Vector2(384, 241)),
				"a 2940x1846 window shows 384x241 and emits view_changed")
		var tall := _cam_limits(cam)
		_check(tall.size == Vector2(384, 241) and tall.end.y >= arena.end.y + 32.0
				and tall.end.y <= arena.end.y + 32.0 + 25.0,
				"boss lock follows the taller view: extra rows around the room, floor 2+ tiles up")
		win.size = Vector2i(3440, 1440)
		await _frames(2)
		var wide := _cam_limits(cam)
		_check(Game.view_size() == Vector2(516, 216) and wide.size == Vector2(516, 216)
				and Rect2(Vector2.ZERO, main.level.pixel_size()).encloses(wide),
				"a 21:9 window widens the view; the lock stays inside the map")
		main.show_title()
		await _frames(2)
		_check(win.canvas_transform.origin == Vector2(66, 0), "title re-centres the design frame in the wide view")
		win.size = keep_size
		win.content_scale_aspect = keep_aspect
		await _frames(2)
		Game.view_changed.disconnect(count)
		_check(Game.view_size() == start_view and win.canvas_transform.origin == Game.frame_offset(),
				"view restored with the window")
	main.show_title()
	await _frames(2)
