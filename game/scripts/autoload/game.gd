extends Node
## Global state: save data (armor capsule halves, worn armor, progress),
## the in-stage checkpoint, and the stats of the worn armor.

signal loadout_changed
signal settings_changed

const InputSetup = preload("res://scripts/core/input_setup.gd")
const ArmorData = preload("res://scripts/armor/armor_data.gd")
const WeaponShot = preload("res://scripts/combat/weapon_shot.gd")

const CHARACTER_IDS := ["ix", "sable", "echo"]
const DEFAULT_PARTY := ["ix", "sable"]

const SAVE_VERSION := 1
const BASE_HP := 16

## Options (separate from the save slot, GDD §8-2 phase 6 accessibility).
const SETTINGS_PATH := "user://settings.cfg"
const DIFFICULTIES := ["easy", "normal", "hard"]
const DIFFICULTY_NAME := {"easy": "쉬움", "normal": "보통", "hard": "어려움"}
## Damage the player takes is multiplied by this.
const DIFFICULTY_DAMAGE := {"easy": 0.5, "normal": 1.0, "hard": 1.5}

var save_path := "user://save.json"
## Debug / test runs turn this off so they never touch the player's save file.
var save_enabled := true
var data := {}
var stats := {}

var checkpoint := Vector2.ZERO
var has_checkpoint := false
var deaths := 0
var settings := default_settings()


func _ready() -> void:
	InputSetup.register()
	get_tree().node_added.connect(_on_node_added)
	new_game()


# --- resolution -------------------------------------------------------------------
## The game draws at 768x432 (RES_SCALE x the 384x216 game area): the world camera
## zooms by RES_SCALE and every CanvasLayer (HUD, menus, sky) is scaled by it, so
## maps, physics and UI layouts keep their 384x216 units, while 2x character art
## shows its extra detail. A CanvasLayer that draws at the full 768x432 sets the
## "native_res" meta before it enters the tree.
const RES_SCALE := 2
const GAME_SIZE := Vector2i(384, 216)
## Windowed sizes offered in OPTIONS (fullscreen fills any monitor).
const WINDOW_SIZES := {"1080p": Vector2i(1536, 864), "2k": Vector2i(2304, 1296), "4k": Vector2i(3072, 1728)}


func _on_node_added(n: Node) -> void:
	if n is CanvasLayer and not n.has_meta("native_res"):
		(n as CanvasLayer).scale = Vector2(RES_SCALE, RES_SCALE)


# --- options ------------------------------------------------------------------

## Automated runs (screenshot tours, galleries, portraits) stay muted whatever the settings say.
var silent := false


func default_settings() -> Dictionary:
	# Music starts off (it startled people at launch); raise it in OPTIONS.
	return {"music": 0, "sfx": 8, "difficulty": "normal", "shake": true, "flashes": true,
			"fullscreen": false, "window": "1080p", "keys": {}, "timer": false}


## Loads user://settings.cfg (ignoring bad values) and applies it.
func load_settings() -> void:
	var cfg := ConfigFile.new()
	if save_enabled and cfg.load(SETTINGS_PATH) == OK:
		var defaults := default_settings()
		for key in defaults:
			var v = cfg.get_value("options", key, defaults[key])
			if typeof(v) == typeof(defaults[key]):
				settings[key] = v
		settings.music = clampi(settings.music, 0, 10)
		settings.sfx = clampi(settings.sfx, 0, 10)
		if not DIFFICULTIES.has(settings.difficulty):
			settings.difficulty = "normal"
		if not WINDOW_SIZES.has(settings.window):
			settings.window = "1080p"
		# Custom keys: only remappable actions, only key codes.
		var keys := {}
		for action in settings.keys:
			if InputSetup.REMAPPABLE.has(action) and typeof(settings.keys[action]) in [TYPE_INT, TYPE_FLOAT]:
				keys[action] = int(settings.keys[action])
		settings.keys = keys
	apply_settings()


func save_settings() -> void:
	if not save_enabled:
		return
	var cfg := ConfigFile.new()
	for key in settings:
		cfg.set_value("options", key, settings[key])
	cfg.save(SETTINGS_PATH)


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
	if DisplayServer.get_name() != "headless":
		var want := DisplayServer.WINDOW_MODE_FULLSCREEN if settings.fullscreen else DisplayServer.WINDOW_MODE_WINDOWED
		if DisplayServer.window_get_mode() != want:
			DisplayServer.window_set_mode(want)
		# Windowed sizes are whole multiples of the game area (crisp integer scaling);
		# fullscreen fills the monitor even when that needs a fractional scale (1080p: x2.5).
		get_tree().root.content_scale_stretch = (Window.CONTENT_SCALE_STRETCH_FRACTIONAL if settings.fullscreen
				else Window.CONTENT_SCALE_STRETCH_INTEGER)
		if not settings.fullscreen:
			_apply_window_size(WINDOW_SIZES.get(settings.window, WINDOW_SIZES["1080p"]))
	settings_changed.emit()


## Resizes the window (clamped to the screen it is on) and centres it.
func _apply_window_size(size: Vector2i) -> void:
	var screen := DisplayServer.window_get_current_screen()
	var usable := DisplayServer.screen_get_usable_rect(screen)
	var fit := size
	if fit.x > usable.size.x or fit.y > usable.size.y:
		var k := minf(float(usable.size.x) / size.x, float(usable.size.y) / size.y)
		fit = Vector2i(Vector2(size) * k)
	if DisplayServer.window_get_size() != fit:
		DisplayServer.window_set_size(fit)
		DisplayServer.window_set_position(usable.position + (usable.size - fit) / 2)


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
	d["hp_bonus"] = clampi(int(parsed.get("hp_bonus", 0)), 0, 32)
	if typeof(parsed.get("records")) == TYPE_DICTIONARY:
		for id in parsed["records"]:
			var r = parsed["records"][id]
			if typeof(id) == TYPE_STRING and typeof(r) == TYPE_DICTIONARY \
					and typeof(r.get("best")) in [TYPE_INT, TYPE_FLOAT] and float(r.best) > 0.0:
				d["records"][id] = {"best": float(r.best), "nodmg": r.get("nodmg", false) == true}
	data = d
	var worn = parsed.get("armor")
	if parsed.get("frame") == "ultimate":
		worn = "ultimate"
	if ArmorData.is_armor(worn) and is_armor_unlocked(worn):
		data["armor"] = worn
	_refresh()
	return true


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
	data["hp_bonus"] = int(data["hp_bonus"]) + amount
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


# --- internals ----------------------------------------------------------------------

func _refresh() -> void:
	stats = ArmorData.compute(armor())
	loadout_changed.emit()
