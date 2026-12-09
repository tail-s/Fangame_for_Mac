extends Node
## Global state: save data (armor capsule halves, worn armor, progress),
## the in-stage checkpoint, and the stats of the worn armor.

signal loadout_changed
signal settings_changed
## The visible game area (view_size()) or its pixel density (px_per_unit()) changed:
## window resized, fullscreen toggled. Anything laid out from the view listens to this.
signal view_changed

const InputSetup = preload("res://scripts/core/input_setup.gd")
const ArmorData = preload("res://scripts/armor/armor_data.gd")
const WeaponShot = preload("res://scripts/combat/weapon_shot.gd")
const MapFormat = preload("res://scripts/level/map_format.gd")

const CHARACTER_IDS := ["ix", "sable", "echo"]
const DEFAULT_PARTY := ["ix", "sable"]

## 2: the `shortcuts` field (E6) and best times that carry the format of the map they
## were set on (F5). Nothing is keyed on the version: every load makes the save follow
## the current maps (_follow_maps), so a file from any build is fixed the moment one of
## its stage maps changes, and untouched while none does.
const SAVE_VERSION := 2
const BASE_HP := 16
## HP-up per tank, and the clamp on the bonus (16 tanks).
const TANK_HP := 2
const HP_BONUS_MAX := 32
## Stage files the save follows (main.gd LEVEL_DIR).
const LEVEL_DIR := "res://levels"

## Options (separate from the save slot, GDD §8-2 phase 6 accessibility).
const SETTINGS_PATH := "user://settings.cfg"
const DIFFICULTIES := ["easy", "normal", "hard"]
const DIFFICULTY_NAME := {"easy": "쉬움", "normal": "보통", "hard": "어려움"}
## Damage the player takes is multiplied by this.
const DIFFICULTY_DAMAGE := {"easy": 0.5, "normal": 1.0, "hard": 1.5}

var save_path := "user://save.json"
## Stage files load_game() follows (F5). Tests point this at a set of future maps.
var maps_dir := LEVEL_DIR
## Tests point this somewhere else.
var settings_path := SETTINGS_PATH
## Debug / test runs turn this off so they never touch the player's save file.
var save_enabled := true
var data := {}
var stats := {}

var checkpoint := Vector2.ZERO
var has_checkpoint := false
## Switch groups fired in this sortie, per stage id (level.gd E6). Like the checkpoint
## they survive a death and are cleared by a stage start and by R (clear_checkpoint()).
var _sortie_groups := {}
var deaths := 0
var settings := default_settings()


func _ready() -> void:
	InputSetup.register()
	_setup_display()
	new_game()


# --- display ----------------------------------------------------------------------
## The game is drawn at the window's own resolution. project.godot stretches a canvas
## that is 384 units wide to the window (stretch mode canvas_items, fractional), so one
## canvas unit is one world unit for the camera, the HUD and the menus alike, and a
## unit covers px_per_unit() device pixels (4 in a 1536x864 window, about 7.66
## fullscreen on a MacBook Air 13"). Aspect "expand" shows more of the game instead of
## bars, so the visible area is NOT a constant: a 16:9 window shows 384x216, the
## 2940x1846 fullscreen shows 384x241, a window wider than 16:9 shows more than 384
## across. Ask view_size() and listen to view_changed; never hardcode 216.
##
## Headless runs (tests) have no window: they keep aspect "keep" and always see
## 384x216, unless `-- --view=WxH` simulates a window of that many pixels.

## Kept so old references compile: canvas units per world unit.
const RES_SCALE := 1
## The design frame every screen was laid out in.
const GAME_SIZE := Vector2i(384, 216)
## Global shader uniform holding px_per_unit() (see fx/pixel_shade.gdshader).
const PX_PER_UNIT_UNIFORM := &"px_per_unit"

static var _view := Vector2(GAME_SIZE)
static var _px_per_unit := 4.0


## Visible game area in world units (384 x 241 fullscreen on the target; 384 x 216 in
## a 16:9 window and in headless runs).
static func view_size() -> Vector2:
	return _view


## How much bigger than the design frame the view is (never negative).
static func view_extra() -> Vector2:
	return (_view - Vector2(GAME_SIZE)).max(Vector2.ZERO)


## Top-left of the centred 384 x 216 design frame inside the view (whole units).
static func frame_offset() -> Vector2:
	return (view_extra() * 0.5).floor()


## The whole view in design-frame coordinates, grown by `margin` on every side: what a
## centred screen must paint to leave no uncovered strip.
static func cover_rect(margin := 0.0) -> Rect2:
	return Rect2(-frame_offset(), _view).grow(margin)


## Device pixels per world unit (the window stretch). Not exactly the same on both
## axes (the view is cut to whole units), so this is their mean.
static func px_per_unit() -> float:
	return _px_per_unit


## Window size asked for with `-- --view=WxH` (device pixels); zero when not given.
var view_arg := Vector2i.ZERO
## Non-zero: the window is pinned to this size and never goes fullscreen (automated
## runs, `--view`). See pin_window().
var pinned_window := Vector2i.ZERO
## Display settings applied last ("fullscreen|preset" or the pinned size), so
## changing the volume does not snap a hand-resized window back.
var _display_applied := ""
## Title bar and borders of this window (device pixels), remembered while it has them.
var _decoration := Vector2i.ZERO
var _decoration_inset := Vector2i.ZERO
## Leaving fullscreen or a maximised window takes the OS a moment, and a size asked
## for meanwhile is dropped: until this time (ticks, ms) the windowed placement is
## applied again whenever the window size changes.
var _place_until := 0
## Usable area of each screen (screen index -> Rect2i) as last seen in a normal window.
## While the window is fullscreen macOS reports the whole screen below the notch
## instead (menu bar and Dock hidden: 2940x1846, not 2940x1696), and it goes on doing
## so for a moment after leaving fullscreen; the presets are sized from this one then.
var _usable_seen := {}
## Until this time (ticks, ms) after leaving fullscreen the reported usable area is
## not trusted (see _usable_rect()); a timer places the window once more after it.
var _settle_until := 0
var _settle_gen := 0
const SETTLE_MS := 750

## Fullscreen switches. macOS animates each one for about half a second and drops a
## switch asked for meanwhile; Godot's mode then still says what was asked (FULLSCREEN
## for a normal window, say), or the window ends in the state asked for first. It also
## refuses fullscreen while the screen is locked. So _watch_mode() runs every frame:
## - Game asks for one switch at a time. A wanted state that changes while a switch is
##   under way is only remembered, and asked for once the window is quiet:
##   SWITCH_GAP_MS after the last request and STABLE_MS without any change.
## - The real state is read from the window itself (_real_fullscreen()), not from the
##   mode alone.
## - A quiet window that is not in the wanted state gets the switch asked for again,
##   at most SWITCH_TRIES times per wanted state (again when the game gets the focus
##   back, e.g. after the screen was unlocked).
## - A switch is the player's own (green button, Ctrl-Cmd-F), and the setting follows
##   it, only when the window changed on its own: into the state Game did not ask for
##   last, and no request of Game's in the last SWITCH_MS.
## Wanted (settings and pin), last asked for (or taken over from the player), and real
## at the last look.
var _full_wanted := false
var _full_asked := false
var _full_seen := false
## When Game last asked for a switch, and when the window last changed (ticks, ms).
var _asked_msec := -100000
var _changed_msec := -100000
## The window as last seen: mode, size, position.
var _seen_mode := -1
var _seen_size := Vector2i.ZERO
var _seen_pos := Vector2i.ZERO
## Switches asked for since the wanted state was last set.
var _switch_tries := 0
const SWITCH_GAP_MS := 1000
const STABLE_MS := 300
const SWITCH_MS := 1500
const SWITCH_TRIES := 2

## Window of automated runs (screenshot tours, flow checks): 16:9, so the view is the
## 384 x 216 design frame at 4 px per unit.
const CAPTURE_WINDOW := Vector2i(1536, 864)


func _setup_display() -> void:
	var window := get_tree().root
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--view="):
			view_arg = _parse_size(arg.trim_prefix("--view="))
	if DisplayServer.get_name() == "headless":
		set_process(false)
		if view_arg != Vector2i.ZERO:
			window.size = view_arg
		else:
			window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	else:
		# _watch_mode() runs every frame, also while the game is paused (OPTIONS from
		# the pause menu).
		process_mode = Node.PROCESS_MODE_ALWAYS
		_full_seen = _real_fullscreen()
		_full_asked = _full_seen
		_full_wanted = _full_seen
		_seen_mode = DisplayServer.window_get_mode()
		_seen_size = DisplayServer.window_get_size()
		_seen_pos = DisplayServer.window_get_position()
		# Notes the usable area and the title bar while the window is still a normal one.
		_usable_content_rect()
		if view_arg != Vector2i.ZERO:
			pinned_window = view_arg
	window.size_changed.connect(_refresh_view)
	_refresh_view(true)


func _process(_delta: float) -> void:
	_watch_mode()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_IN:
		# Fullscreen may have been refused while the game was in the background or the
		# screen locked: try again.
		_switch_tries = 0


## "2940x1846" -> Vector2i(2940, 1846); zero for anything else.
static func _parse_size(text: String) -> Vector2i:
	var parts := text.to_lower().split("x")
	if parts.size() != 2 or not parts[0].is_valid_int() or not parts[1].is_valid_int():
		return Vector2i.ZERO
	var size := Vector2i(int(parts[0]), int(parts[1]))
	return size if size.x >= 64 and size.y >= 64 else Vector2i.ZERO


## Reads the view from the root window (its visible rect is in canvas units, its
## stretch transform maps them to device pixels) and tells everyone when it changed.
func _refresh_view(force := false) -> void:
	var window := get_tree().root
	var view := window.get_visible_rect().size
	var stretch := window.get_stretch_transform().get_scale()
	var ppu := (stretch.x + stretch.y) * 0.5
	if view.x < 1.0 or view.y < 1.0 or ppu <= 0.0:
		return  # minimised
	if Time.get_ticks_msec() < _place_until:
		_place_windowed.call_deferred()
	if not force and view.is_equal_approx(_view) and is_equal_approx(ppu, _px_per_unit):
		return
	_view = view
	_px_per_unit = ppu
	RenderingServer.global_shader_parameter_set(PX_PER_UNIT_UNIFORM, ppu)
	view_changed.emit()


## Pins the window: automated runs call this so they never go fullscreen and their
## captures do not depend on the stored settings. `size` zero = the `--view` size if
## one was given, else CAPTURE_WINDOW.
func pin_window(size := Vector2i.ZERO) -> void:
	if size == Vector2i.ZERO:
		size = view_arg if view_arg != Vector2i.ZERO else CAPTURE_WINDOW
	pinned_window = size
	_apply_display()


# --- windowed presets -------------------------------------------------------------
## Windowed sizes offered in OPTIONS, as a share of the usable area of the screen the
## window is on (below the menu bar, beside the Dock, title bar taken off). "fit"
## fills it (a maximised window); nothing is ever larger than the screen.
const WINDOW_PRESETS := {"fit": 1.0, "large": 0.8, "medium": 0.6}
const WINDOW_ORDER := ["fit", "large", "medium"]
const WINDOW_NAME := {"fit": "최대", "large": "크게", "medium": "보통"}
const WINDOW_DEFAULT := "fit"
## No window is made smaller than this (1 px per unit).
const WINDOW_MIN := Vector2i(384, 216)


## Content size in device pixels of a windowed preset on the current screen; zero in
## headless runs.
func window_preset_size(id: String) -> Vector2i:
	if DisplayServer.get_name() == "headless":
		return Vector2i.ZERO
	var share: float = WINDOW_PRESETS.get(id, 1.0)
	var size := Vector2(_usable_content_rect().size) * share
	# Even numbers: a Retina desktop places windows in points of two pixels.
	return (Vector2i((size * 0.5).round()) * 2).max(WINDOW_MIN)


## The part of the current screen this window's content can cover: the usable area
## minus the title bar and borders.
func _usable_content_rect() -> Rect2i:
	var usable := _usable_rect()
	if (DisplayServer.window_get_mode() in [DisplayServer.WINDOW_MODE_WINDOWED, DisplayServer.WINDOW_MODE_MAXIMIZED]
			and not DisplayServer.window_get_flag(DisplayServer.WINDOW_FLAG_BORDERLESS) and not _settling()):
		_decoration = DisplayServer.window_get_size_with_decorations() - DisplayServer.window_get_size()
		_decoration_inset = DisplayServer.window_get_position() - DisplayServer.window_get_position_with_decorations()
	# Fullscreen or borderless right now: the title bar seen last still applies.
	return Rect2i(usable.position + _decoration_inset, (usable.size - _decoration).max(WINDOW_MIN))


## Usable area of the window's screen (below the menu bar, beside the Dock). What the
## OS reports while fullscreen, or just after leaving it, is the whole screen: the
## area seen last in a normal window on this screen is used then.
func _usable_rect() -> Rect2i:
	var screen := DisplayServer.window_get_current_screen()
	var live := DisplayServer.screen_get_usable_rect(screen)
	if _is_fullscreen() or _settling():
		return _usable_seen.get(screen, live)
	_usable_seen[screen] = live
	return live


func _settling() -> bool:
	return Time.get_ticks_msec() < _settle_until


## The window just left fullscreen (or is about to): distrust the usable area for a
## moment, then place the window once more with the real one.
func _begin_settle() -> void:
	_settle_until = Time.get_ticks_msec() + SETTLE_MS
	_settle_gen += 1
	# Real time, also while the tree is paused (OPTIONS from the pause menu) or hit-stop
	# slows the game down.
	get_tree().create_timer(SETTLE_MS / 1000.0, true, false, true).timeout.connect(
			_on_settled.bind(_settle_gen))


func _on_settled(gen: int) -> void:
	if gen != _settle_gen:
		return  # left fullscreen again since: that timer finishes the job
	_settle_until = 0
	if _is_fullscreen() or _full_wanted:
		return
	_place_windowed()


## Brings the window into the wanted fullscreen state, one switch at a time, and
## follows switches the player makes through macOS (see the notes at _full_wanted).
## Runs every frame and after every display settings change.
func _watch_mode() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var now := Time.get_ticks_msec()
	var mode := DisplayServer.window_get_mode()
	var size := DisplayServer.window_get_size()
	var pos := DisplayServer.window_get_position()
	if mode != _seen_mode or size != _seen_size or pos != _seen_pos:
		_seen_mode = mode
		_seen_size = size
		_seen_pos = pos
		_changed_msec = now
	var full := _real_fullscreen()
	if full != _full_seen:
		_full_seen = full
		if not full:
			_begin_settle()
		if full != _full_asked and now - _asked_msec >= SWITCH_MS:
			# Not Game's doing: the player switched through macOS. The setting follows,
			# so OPTIONS shows the truth, and leaving fullscreen this way gives the
			# window the chosen preset's size instead of the one it had before. A
			# pinned window goes back below.
			_full_asked = full
			_switch_tries = 0
			if pinned_window == Vector2i.ZERO and settings.fullscreen != full:
				set_setting("fullscreen", full)
				return
	if now - _asked_msec < SWITCH_GAP_MS or now - _changed_msec < STABLE_MS:
		return  # a switch may be under way: asking now would be dropped
	if full == _full_wanted:
		_full_asked = full
	elif _switch_tries < SWITCH_TRIES:
		_ask_mode(_full_wanted)


## Asks macOS for fullscreen (`full`) or a normal window.
func _ask_mode(full: bool) -> void:
	_full_asked = full
	_asked_msec = Time.get_ticks_msec()
	_switch_tries += 1
	if full:
		_usable_content_rect()  # last look at the usable area while it is the real one
		_place_until = 0
	else:
		_begin_settle()
	# After a dropped switch Godot's mode can say FULLSCREEN for a normal window.
	# Asking for the mode it already shows would do nothing; asking for the other one
	# makes Godot switch the window, which then goes where it should.
	var to_full := full if _is_fullscreen() == _real_fullscreen() else not full
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if to_full
			else DisplayServer.WINDOW_MODE_WINDOWED)
	if not full:
		_place_until = _asked_msec + 3000
		_place_windowed()


# --- options ------------------------------------------------------------------

## Automated runs (screenshot tours, galleries, portraits) stay muted whatever the settings say.
var silent := false


## Revision of the display defaults stored in the settings file. A file from before
## revision 1 (fixed 768x432 render, windowed by default) switches to fullscreen once.
const DISPLAY_REV := 1


func default_settings() -> Dictionary:
	# Music starts off (it startled people at launch); raise it in OPTIONS.
	return {"music": 0, "sfx": 8, "difficulty": "normal", "shake": true, "flashes": true,
			"fullscreen": true, "window": WINDOW_DEFAULT, "keys": {}, "timer": false,
			"display_rev": DISPLAY_REV}


## Loads user://settings.cfg (ignoring bad values) and applies it.
func load_settings() -> void:
	var cfg := ConfigFile.new()
	var migrated := false
	if save_enabled and cfg.load(settings_path) == OK:
		var defaults := default_settings()
		var rev = cfg.get_value("options", "display_rev", 0)
		var old_display: bool = typeof(rev) != TYPE_INT or rev < DISPLAY_REV
		for key in defaults:
			var v = cfg.get_value("options", key, defaults[key])
			if typeof(v) == typeof(defaults[key]):
				settings[key] = v
		settings.music = clampi(settings.music, 0, 10)
		settings.sfx = clampi(settings.sfx, 0, 10)
		if not DIFFICULTIES.has(settings.difficulty):
			settings.difficulty = "normal"
		if not WINDOW_PRESETS.has(settings.window):
			settings.window = WINDOW_DEFAULT
		if old_display:
			# One-time: a stored fullscreen=false was only the old default.
			settings.fullscreen = true
			settings.window = WINDOW_DEFAULT
			migrated = true
		settings.display_rev = DISPLAY_REV
		# Custom keys: only remappable actions, only key codes.
		var keys := {}
		for action in settings.keys:
			if InputSetup.REMAPPABLE.has(action) and typeof(settings.keys[action]) in [TYPE_INT, TYPE_FLOAT]:
				keys[action] = int(settings.keys[action])
		settings.keys = keys
	apply_settings()
	if migrated:
		save_settings()


func save_settings() -> void:
	if not save_enabled:
		return
	var cfg := ConfigFile.new()
	for key in settings:
		cfg.set_value("options", key, settings[key])
	cfg.save(settings_path)


func set_setting(key: String, value) -> void:
	settings[key] = value
	apply_settings()
	save_settings()


func apply_settings() -> void:
	InputSetup.rebuild_keys(settings.get("keys", {}))
	var audio := get_node_or_null("/root/Audio")
	if audio != null:
		if silent:
			audio.set_volumes(0.0, 0.0)
		else:
			audio.set_volumes(settings.music / 10.0, settings.sfx / 10.0)
	_apply_display()
	settings_changed.emit()


## Window mode and size from the settings (or the pinned window). Mode switches are
## asynchronous on macOS: the new view arrives later through view_changed. Only a
## change of the display settings (or the pin) does anything here, never a volume or
## key change, so a hand-resized window stays as it is. The switch itself is asked for
## by _watch_mode(), right away when no other switch is under way, else as soon as it
## is over: the last choice wins however fast the OPTIONS row is pressed.
func _apply_display() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var pinned := pinned_window != Vector2i.ZERO
	var want_full: bool = settings.fullscreen and not pinned
	var key := str(pinned_window) if pinned else "%s|%s" % [settings.fullscreen, settings.window]
	if key == _display_applied and want_full == _full_wanted:
		return
	_display_applied = key
	_full_wanted = want_full
	_switch_tries = 0
	_place_until = 0
	if not want_full:
		_place_until = Time.get_ticks_msec() + 3000
		_place_windowed()
	_watch_mode()


## What Godot's window mode says: fullscreen. See _real_fullscreen().
func _is_fullscreen() -> bool:
	return DisplayServer.window_get_mode() in [DisplayServer.WINDOW_MODE_FULLSCREEN,
			DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN]


## The window really is fullscreen. After a switch macOS dropped or refused, Godot's
## mode can say FULLSCREEN for a normal window (seen: a 2352x1306 window with its title
## bar). A real fullscreen window has no title bar and spans its screen's width; either
## is enough here, so a fullscreen window is never taken for a normal one.
func _real_fullscreen() -> bool:
	if not _is_fullscreen():
		return false
	var size := DisplayServer.window_get_size()
	if DisplayServer.window_get_size_with_decorations() == size:
		return true
	return size.x >= DisplayServer.screen_get_size(DisplayServer.window_get_current_screen()).x


## Puts the window where the settings (or the pin) want it. Safe to call again: it
## only touches what differs.
func _place_windowed() -> void:
	if _full_wanted:
		return  # fullscreen asked for or about to be: a new size would only get in its way
	if _is_fullscreen():
		# Still leaving fullscreen: called again when the window size changes. (After a
		# dropped switch this is also a normal window Godot takes for fullscreen; a mode
		# change here would send it fullscreen, so it keeps its size.)
		return
	var maximized := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_MAXIMIZED
	var pinned := pinned_window != Vector2i.ZERO
	if not pinned and float(WINDOW_PRESETS.get(settings.window, 1.0)) >= 1.0:
		# "fit": the OS knows best how to fill the usable area.
		if not maximized:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_MAXIMIZED)
		return
	if maximized:
		# A maximised window refuses a new size.
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	if pinned:
		_place_window(pinned_window, true)
	else:
		_place_window(window_preset_size(settings.window), false)


## Resizes the window's content to `size` device pixels and centres it on the usable
## area of its screen. A normal window is shrunk to fit (keeping its aspect). An
## `exact` one that does not fit drops its title bar instead: macOS only lets a
## borderless window be larger than the usable area, which is how captures at the
## fullscreen size are made without going fullscreen.
func _place_window(size: Vector2i, exact: bool) -> void:
	var area := _usable_content_rect()
	var fits := size.x <= area.size.x and size.y <= area.size.y
	var borderless := exact and not fits
	if DisplayServer.window_get_flag(DisplayServer.WINDOW_FLAG_BORDERLESS) != borderless:
		DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, borderless)
	var fit := size
	if borderless:
		var screen := DisplayServer.window_get_current_screen()
		area = Rect2i(DisplayServer.screen_get_position(screen), DisplayServer.screen_get_size(screen))
	elif not fits:
		var k := minf(float(area.size.x) / size.x, float(area.size.y) / size.y)
		fit = Vector2i(Vector2(size) * k)
	if DisplayServer.window_get_size() != fit:
		DisplayServer.window_set_size(fit)
	var pos := area.position + ((area.size - fit) / 2).max(Vector2i.ZERO)
	if DisplayServer.window_get_position() != pos:
		DisplayServer.window_set_position(pos)


func damage_taken_mult() -> float:
	return DIFFICULTY_DAMAGE.get(settings.difficulty, 1.0)


# --- save file ------------------------------------------------------------------

func default_data() -> Dictionary:
	return {
		"version": SAVE_VERSION,
		# Armor capsule halves collected ("brave_1", ...; see ArmorData.CAPSULE_CODES).
		"unlocked": [],
		"armor": "neutral",
		"cleared": [],
		"collected": [],
		"hp_bonus": 0,
		"weapons": [],
		"party": DEFAULT_PARTY.duplicate(),
		"ultimate": false,
		"flags": [],
		# Optional challenge records per stage (GDD §2-3: time pressure only as a
		# chosen challenge): {"best": seconds, "nodmg": bool}
		"records": {},
		# Opened shortcut gates: stage id -> switch groups declared persist=1 (E6).
		"shortcuts": {},
	}


func new_game() -> void:
	data = default_data()
	_refresh()


func has_save() -> bool:
	return FileAccess.file_exists(save_path)


func save_game() -> void:
	if not save_enabled:
		return
	var f := FileAccess.open(save_path, FileAccess.WRITE)
	if f == null:
		push_warning("save failed: %s" % error_string(FileAccess.get_open_error()))
		return
	f.store_string(JSON.stringify(data, "\t"))


## Loads and validates the save file. Unknown / broken fields fall back to defaults.
func load_game() -> bool:
	if not has_save():
		return false
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(save_path)) != OK:
		return false
	var parsed = json.data
	if typeof(parsed) != TYPE_DICTIONARY:
		return false
	var d := default_data()
	for key in ["unlocked", "cleared", "collected", "weapons", "flags"]:
		if typeof(parsed.get(key)) == TYPE_ARRAY:
			for v in parsed[key]:
				if typeof(v) == TYPE_STRING and not d[key].has(v):
					d[key].append(v)
	# Part ids from the old mix-and-match system become armor halves.
	var halves := []
	for id in d["unlocked"]:
		var h: String = ArmorData.OLD_PART_TO_HALF.get(id, id)
		if ArmorData.CAPSULE_CODES.values().has(h) and not halves.has(h):
			halves.append(h)
	d["unlocked"] = halves
	d["weapons"] = d["weapons"].filter(func(id): return WeaponShot.ORDER.has(id))
	if _valid_party(parsed.get("party")):
		d["party"] = parsed["party"].duplicate()
	d["ultimate"] = parsed.get("ultimate", false) == true
	d["hp_bonus"] = clampi(int(parsed.get("hp_bonus", 0)), 0, HP_BONUS_MAX)
	if typeof(parsed.get("records")) == TYPE_DICTIONARY:
		for id in parsed["records"]:
			var r = parsed["records"][id]
			if typeof(id) == TYPE_STRING and typeof(r) == TYPE_DICTIONARY \
					and typeof(r.get("best")) in [TYPE_INT, TYPE_FLOAT] and float(r.best) > 0.0:
				d["records"][id] = {"best": float(r.best), "nodmg": r.get("nodmg", false) == true}
				if typeof(r.get("map")) in [TYPE_INT, TYPE_FLOAT]:
					d["records"][id]["map"] = int(r.map)
	if typeof(parsed.get("shortcuts")) == TYPE_DICTIONARY:
		for id in parsed["shortcuts"]:
			var groups = parsed["shortcuts"][id]
			if typeof(id) == TYPE_STRING and typeof(groups) == TYPE_ARRAY:
				var ok: Array = groups.filter(func(g): return typeof(g) == TYPE_STRING)
				if not ok.is_empty():
					d["shortcuts"][id] = ok
	var version = parsed.get("version", 1)
	var changed: bool = typeof(version) not in [TYPE_INT, TYPE_FLOAT] or int(version) != SAVE_VERSION
	changed = _follow_maps(d, stage_maps(maps_dir)) or changed
	data = d
	var worn = parsed.get("armor")
	if parsed.get("frame") == "ultimate":
		worn = "ultimate"
	if ArmorData.is_armor(worn) and is_armor_unlocked(worn):
		data["armor"] = worn
	_refresh()
	if changed:
		save_game()
	return true


# --- the save follows the maps (F5) ------------------------------------------------

## dir -> stage_maps() result (the maps do not change while the game runs).
static var _maps := {}
## A tile-keyed tank id: "<stage>_hp_<x>_<y>" (map_format.gd tank_id without `id=`).
static var _tile_tank := RegEx.create_from_string("^(.+)_hp_\\d+_\\d+$")


## The stage maps as the save sees them: stage id -> {"format": 1 or 2, "tanks":
## {tank id: true}} (map_format.gd tank_info), read once per directory.
static func stage_maps(dir := LEVEL_DIR) -> Dictionary:
	if not _maps.has(dir):
		var out := {}
		for file in DirAccess.get_files_at(dir):
			if file.ends_with(".txt"):
				var info := MapFormat.tank_info(FileAccess.get_file_as_string(dir.path_join(file)))
				if info.id != "":
					out[info.id] = info
		_maps[dir] = out
	return _maps[dir]


## Makes save data `d` follow the current maps (F5); true when anything changed. It runs
## on every load whatever the file's version, and running it twice changes nothing:
## - a tile-keyed tank id its stage's map no longer places (the tank moved, or the map
##   now gives its tanks stable `id=` ids) is dropped, so a moved tank cannot pay twice;
## - the HP bonus is recounted, TANK_HP per collected tank ("collected" holds tank ids
##   only; capsules live in "unlocked"), so a bonus never outlives its tanks;
## - a best time set on an older format of its stage's map is dropped (the redesigned
##   maps are longer; a record without "map" was set on format 1).
## A stage with no map file keeps everything; capsules, clears, weapons, flags and
## shortcuts are never touched.
func _follow_maps(d: Dictionary, maps: Dictionary) -> bool:
	var collected: Array = d["collected"].filter(func(id): return not _stale_tank(id, maps))
	var bonus := clampi(collected.size() * TANK_HP, 0, HP_BONUS_MAX)
	var changed: bool = collected.size() != d["collected"].size() or bonus != int(d["hp_bonus"])
	d["collected"] = collected
	d["hp_bonus"] = bonus
	for id in d["records"].keys():
		if maps.has(id) and int(d["records"][id].get("map", 1)) != int(maps[id].format):
			d["records"].erase(id)
			changed = true
	d["version"] = SAVE_VERSION
	return changed


static func _stale_tank(id: String, maps: Dictionary) -> bool:
	var m := _tile_tank.search(id)
	if m == null:
		return false
	var stage := m.get_string(1)
	return maps.has(stage) and not maps[stage].tanks.has(id)


# --- armor ------------------------------------------------------------------------

## Capsule half collected ("brave_1" ...).
func is_unlocked(id: String) -> bool:
	return data["unlocked"].has(id)


func unlock(id: String) -> void:
	if not is_unlocked(id):
		data["unlocked"].append(id)
		save_game()


func unlock_all() -> void:
	for id in ArmorData.CAPSULE_CODES.values():
		if not data["unlocked"].has(id):
			data["unlocked"].append(id)
	for id in WeaponShot.ORDER:
		if not data["weapons"].has(id):
			data["weapons"].append(id)
	save_game()


func is_armor_unlocked(armor: String) -> bool:
	match armor:
		"neutral":
			return true
		"ultimate":
			return data.get("ultimate", false)
	return is_unlocked(armor + "_1") and is_unlocked(armor + "_2")


## Unlocked armors in ArmorData.ARMORS order.
func armors_unlocked() -> Array:
	return ArmorData.ARMORS.filter(func(a): return is_armor_unlocked(a))


func armor() -> String:
	return data.get("armor", "neutral")


func set_armor(armor_id: String) -> bool:
	if not ArmorData.is_armor(armor_id) or not is_armor_unlocked(armor_id):
		return false
	data["armor"] = armor_id
	_refresh()
	save_game()
	return true


## Next / previous unlocked armor after the worn one (quick swap, armor lab).
func cycle_armor(step: int) -> String:
	var list := armors_unlocked()
	var i := list.find(armor())
	return list[posmod(i + step, list.size())]


# --- Ultimate Armor IX & story flags ---------------------------------------------

func unlock_ultimate() -> void:
	data["ultimate"] = true
	save_game()


func is_ultimate() -> bool:
	return armor() == "ultimate"


func has_flag(flag: String) -> bool:
	return data["flags"].has(flag)


func set_flag(flag: String) -> void:
	if not has_flag(flag):
		data["flags"].append(flag)
		save_game()


# --- weapons & party -------------------------------------------------------------

func unlock_weapon(id: String) -> void:
	if WeaponShot.ORDER.has(id) and not data["weapons"].has(id):
		data["weapons"].append(id)
		save_game()


## ["buster"] + unlocked special weapons in boss order.
func weapons_available() -> Array:
	var out := ["buster"]
	for id in WeaponShot.ORDER:
		if data["weapons"].has(id):
			out.append(id)
	return out


func party() -> Array:
	return data["party"]


func set_party(ids: Array) -> bool:
	if not _valid_party(ids):
		return false
	data["party"] = ids.duplicate()
	save_game()
	return true


func _valid_party(ids) -> bool:
	if typeof(ids) != TYPE_ARRAY or ids.is_empty() or ids.size() > 2:
		return false
	for id in ids:
		if not CHARACTER_IDS.has(id) or ids.count(id) > 1:
			return false
	return true


## Capsule halves collected (of ArmorData.CAPSULE_CODES.size()).
func unlocked_count() -> int:
	return data["unlocked"].size()


## The worn set as a four-slot loadout (visuals, HUD).
func loadout() -> Dictionary:
	return ArmorData.set_loadout(armor())


# --- progress -----------------------------------------------------------------------

func is_collected(id: String) -> bool:
	return data["collected"].has(id)


func collect(id: String) -> void:
	if not is_collected(id):
		data["collected"].append(id)
		save_game()


func add_hp_bonus(amount: int) -> void:
	data["hp_bonus"] = clampi(int(data["hp_bonus"]) + amount, 0, HP_BONUS_MAX)
	save_game()


func max_hp() -> int:
	return BASE_HP + int(data["hp_bonus"])


func mark_cleared(stage_id: String) -> void:
	if not data["cleared"].has(stage_id):
		data["cleared"].append(stage_id)
	save_game()


## Stores a stage clear for the challenge records; returns true on a new best time.
func record_clear(stage_id: String, seconds: float, no_damage: bool) -> bool:
	var r: Dictionary = data["records"].get(stage_id, {})
	var new_best: bool = not r.has("best") or seconds < float(r.best)
	if new_best:
		r["best"] = snappedf(seconds, 0.01)
	r["nodmg"] = r.get("nodmg", false) or no_damage
	# The map format it was set on (F5: a redesigned map drops older records).
	r["map"] = int(stage_maps(maps_dir).get(stage_id, {}).get("format", 1))
	data["records"][stage_id] = r
	save_game()
	return new_best


func record(stage_id: String) -> Dictionary:
	return data.get("records", {}).get(stage_id, {})


## "1:23.45" style clock.
static func clock(seconds: float) -> String:
	var t := maxf(seconds, 0.0)
	return "%d:%05.2f" % [int(t / 60.0), fmod(t, 60.0)]


func is_cleared(stage_id: String) -> bool:
	return data["cleared"].has(stage_id)


func set_checkpoint(pos: Vector2) -> void:
	checkpoint = pos
	has_checkpoint = true


func clear_checkpoint() -> void:
	has_checkpoint = false
	_sortie_groups = {}


# --- switch groups (level.gd E6) ---------------------------------------------------

## Groups fired in this sortie on `stage_id`.
func sortie_groups(stage_id: String) -> Array:
	return _sortie_groups.get(stage_id, [])


## Shortcut groups opened for good on `stage_id` (saved).
func shortcut_groups(stage_id: String) -> Array:
	return data.get("shortcuts", {}).get(stage_id, [])


## A switch group fired: remembered for the sortie, and saved when it is a shortcut.
func remember_group(stage_id: String, group: String, persist: bool) -> void:
	if not _sortie_groups.has(stage_id):
		_sortie_groups[stage_id] = []
	if not _sortie_groups[stage_id].has(group):
		_sortie_groups[stage_id].append(group)
	if persist and not shortcut_groups(stage_id).has(group):
		if not data.has("shortcuts"):
			data["shortcuts"] = {}
		if not data["shortcuts"].has(stage_id):
			data["shortcuts"][stage_id] = []
		data["shortcuts"][stage_id].append(group)
		save_game()


# --- internals ----------------------------------------------------------------------

func _refresh() -> void:
	stats = ArmorData.compute(armor())
	loadout_changed.emit()
