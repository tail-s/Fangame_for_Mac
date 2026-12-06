extends CanvasLayer
## ARMOR LAB (GDD v0.2 §4-1, §7-2, phase 15): pick IX's armor set among the unlocked
## ones (기본 / 블레이브 / 부스트 / 디펜스 / 레인저 / 얼티밋). Opened from stage select
## or at a checkpoint (safe zone). Locked armors show how many capsule halves are found.
## Laid out in the 384 x 216 design frame centred in the live view; the background
## covers the whole view and the status line sits at its bottom edge (both follow
## Game.view_changed).

signal closed

const ArmorData = preload("res://scripts/armor/armor_data.gd")
const PlayerVisual = preload("res://scripts/player/sprite_visual.gd")
const PreviewPuppet = preload("res://scripts/player/preview_puppet.gd")

const C_TEXT := Color("d7edf3")
const C_DIM := Color("6f8fae")
const C_ACCENT := Color("3de0ee")
const ROWS := ["neutral", "brave", "boost", "defense", "ranger", "ultimate", "close"]

var selected := 0
var _bg: ColorRect
var _labels: Array = []
var _info: Label
var _role: Label
var _status: Label
var _cursor: ColorRect
var _preview: Node2D
var _puppet
var _guard := 2


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 25
	_bg = ColorRect.new()
	_bg.color = Color(0.04, 0.07, 0.15, 0.94)
	_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_bg)
	var panel := ColorRect.new()
	panel.color = Color("1a3552")
	panel.position = Vector2(10, 28)
	panel.size = Vector2(108, 150)
	# The preview is drawn inside the panel: wide wings (Boost, Ultimate) end at its edges.
	panel.clip_contents = true
	add_child(panel)
	_make_label("ARMOR LAB / IX", 11, Vector2(10, 6), Vector2(364, 16), C_ACCENT)

	_puppet = PreviewPuppet.new()
	_preview = PlayerVisual.new()
	_preview.player = _puppet
	# Feet at design (64, 168); the HD figures with their helmets (up to about 46 units
	# tall with Ultimate's crown) fit under the panel's top edge at this scale.
	_preview.position = Vector2(54, 140)
	_preview.scale = Vector2(2.6, 2.6)
	panel.add_child(_preview)

	_cursor = ColorRect.new()
	_cursor.color = Color(0.0, 0.72, 0.75, 0.2)
	_cursor.size = Vector2(250, 12)
	add_child(_cursor)
	for i in ROWS.size():
		_labels.append(_make_label("", 9, Vector2(128, 26 + i * 13), Vector2(250, 12), C_TEXT))
	_role = _make_label("", 9, Vector2(128, 122), Vector2(250, 12), Color("f0b84a"))
	_info = _make_label("", 8, Vector2(128, 136), Vector2(250, 40), C_DIM)
	_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status = _make_label("", 8, Vector2(10, 202), Vector2(364, 12), C_DIM)
	_status.text = "↑↓ 선택   Z 장착   Esc 닫기   (전투 중 G: 다음 아머로 교체)"
	selected = maxi(ROWS.find(Game.armor()), 0)
	_layout()
	Game.view_changed.connect(_layout)
	_refresh()


## Centres the design frame in the live view; background and status line reach its edges.
func _layout() -> void:
	offset = Game.frame_offset()
	var cover := Game.cover_rect(1.0)
	_bg.position = cover.position
	_bg.size = cover.size
	# y 202 in a 216-unit view.
	_status.position.y = Game.cover_rect().end.y - 14.0


func _process(delta: float) -> void:
	_puppet.anim_time += delta
	if _guard > 0:
		_guard -= 1
		return
	var row: String = ROWS[selected]
	if Input.is_action_just_pressed("move_down"):
		selected = (selected + 1) % ROWS.size()
	elif Input.is_action_just_pressed("move_up"):
		selected = (selected - 1 + ROWS.size()) % ROWS.size()
	elif Input.is_action_just_pressed("confirm"):
		if row == "close":
			closed.emit()
			return
		_equip(row)
	elif Input.is_action_just_pressed("cancel"):
		closed.emit()
		return
	_refresh()


func _equip(armor: String) -> void:
	if Game.set_armor(armor):
		_flash("%s 장착" % ArmorData.ARMOR_NAME_KO[armor])
	elif armor == "ultimate":
		_flash("얼티밋 아머 미획득 — 히든 보스를 찾아보세요")
	else:
		_flash("%s 미완성 — 캡슐 두 개를 모두 모으세요" % ArmorData.ARMOR_NAME_KO[armor])


## Capsule halves found for a field armor (0..2).
func _halves(armor: String) -> int:
	var n := 0
	for h in [1, 2]:
		if Game.is_unlocked("%s_%d" % [armor, h]):
			n += 1
	return n


func _refresh() -> void:
	var worn := Game.armor()
	var sel: String = ROWS[selected]
	# Preview the highlighted armor if it can be worn, else the worn one.
	var shown := sel if Game.is_armor_unlocked(sel) else worn
	_preview.part_armor = ArmorData.set_loadout(shown)
	for i in ROWS.size():
		var row: String = ROWS[i]
		var l: Label = _labels[i]
		var on := i == selected
		var color := C_ACCENT if on else C_TEXT
		var text := ""
		if row == "close":
			text = "닫기"
		else:
			var have := Game.is_armor_unlocked(row)
			var mark := "▶ " if row == worn else "   "
			if have:
				text = "%s%s" % [mark, ArmorData.ARMOR_NAME_KO[row]]
				if not on:
					color = ArmorData.ARMOR_COLOR[row]
			elif row == "ultimate":
				text = "   ???  (히든 보스 보상)"
				color = C_ACCENT if on else C_DIM
			else:
				text = "   ???  (캡슐 %d / 2)" % _halves(row)
				color = C_ACCENT if on else C_DIM
		l.text = text
		l.add_theme_color_override("font_color", color)
	_cursor.position = Vector2(124, 25 + selected * 13)
	if sel == "close":
		_role.text = ""
		_info.text = "캡슐 %d / %d 회수" % [Game.unlocked_count(), ArmorData.CAPSULE_CODES.size()]
	elif Game.is_armor_unlocked(sel):
		_role.text = ArmorData.ARMOR_ROLE[sel]
		_info.text = ArmorData.ARMOR_DESC[sel]
	else:
		_role.text = "미획득"
		_info.text = ArmorData.ARMOR_ROLE[sel]


func _flash(text: String) -> void:
	_status.text = text
	_status.add_theme_color_override("font_color", C_ACCENT)


func _make_label(text: String, size: int, pos: Vector2, box: Vector2, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.position = pos
	l.size = box
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color("0a1326"))
	l.add_theme_constant_override("outline_size", 2)
	add_child(l)
	return l
