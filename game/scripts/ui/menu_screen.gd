extends CanvasLayer
## Keyboard / gamepad list menu used for the title, stage select, options and pause.
## items: [{"id": String, "text": String, "note": String (optional),
##          "adjust": bool (optional: ← / → emit `adjusted`)}]
## Up to 5 items: roomy layout with every note shown. More items: compact
## scrolling list, and only the selected item's note is shown at the bottom.
## Laid out in the 384 x 216 design frame, centred in the live view (layer offset =
## Game.frame_offset()); the dim shade covers the whole view and the footer sits at
## the view's bottom edge. Both follow Game.view_changed (fullscreen toggled while
## the menu is open).

signal chosen(id: String)
signal cancelled
## ← / → on an item with "adjust": true. dir is -1 or 1.
signal adjusted(id: String, dir: int)
## The selected row changed (also sent once when the menu opens).
signal highlighted(index: int)

const C_TEXT := Color("d7edf3")
const C_DIM := Color("6f8fae")
const C_ACCENT := Color("3de0ee")
const ROOMY_MAX := 5
const COMPACT_ROWS := 7
const COMPACT_STEP := 13
## layout "split" (stage select): title top-left, stats top-right, list in the
## right column, details under it; the left side is left free for a preview panel.
const SPLIT_X := 194.0
const SPLIT_W := 182.0
const SPLIT_Y := 30.0

var title := ""
var subtitle := ""
var footer := ""
var items: Array = []
var dim := false
var selected := 0
var layout := ""

var _rows: Array = []
var _shade: ColorRect
var _footer: Label
var _cursor: ColorRect
var _detail: Label
var _more_up: Label
var _more_down: Label
var _top := 0
var _guard := 2  # ignore the press that opened this menu


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 20
	if dim:
		_shade = ColorRect.new()
		_shade.color = Color(0.04, 0.07, 0.15, 0.75)
		_shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_shade)
	var title_l := _label(title, 20, Vector2(0, 28 if not _compact() else 18), C_TEXT)
	var sub_l := _label(subtitle, 9, Vector2(0, 56 if not _compact() else 46), C_ACCENT)
	if _split():
		title_l.position = Vector2(10, 0)
		title_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		sub_l.position = Vector2(SPLIT_X - 4, 8)
		sub_l.size.x = SPLIT_W + 4
		sub_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		sub_l.add_theme_font_size_override("font_size", 7)
	_cursor = ColorRect.new()
	_cursor.color = Color(0.0, 0.72, 0.75, 0.18)
	_cursor.size = Vector2(300, 15 if not _compact() else 12)
	add_child(_cursor)
	for i in items.size():
		var it: Dictionary = items[i]
		if _compact():
			_rows.append([_label(it.text, 10, Vector2.ZERO, C_TEXT), null])
		else:
			var row := _label(it.text, 11, Vector2(0, 80 + i * 22), C_TEXT)
			var note := _label(it.get("note", ""), 7, Vector2(0, 93 + i * 22), C_DIM)
			_rows.append([row, note])
	if _compact():
		# Selected item's note: up to two lines between the list and the footer.
		_detail = _label("", 7, Vector2(16, 172), Color("a9c4d6"))
		_detail.size = Vector2(352, 24)
		if _split():
			_detail.position = Vector2(SPLIT_X - 4, 169)
			_detail.size = Vector2(SPLIT_W + 4, 30)
			_detail.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			_detail.autowrap_mode = TextServer.AUTOWRAP_WORD
		_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_detail.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_more_up = _label("▲", 7, Vector2(0, 74), C_DIM)
		_more_down = _label("▼", 7, Vector2(0, 72 + (COMPACT_ROWS - 1) * COMPACT_STEP + 2), C_DIM)
		for l in [_more_up, _more_down]:
			l.size.x = 352
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		if _split():
			_more_up.position = Vector2(SPLIT_X, SPLIT_Y + 2)
			_more_down.position = Vector2(SPLIT_X, SPLIT_Y + (COMPACT_ROWS - 1) * COMPACT_STEP + 2)
			for l in [_more_up, _more_down]:
				l.size.x = SPLIT_W - 4
	_footer = _label(footer, 8, Vector2(0, 200), C_DIM)
	_layout()
	Game.view_changed.connect(_layout)
	_refresh()


## Centres the design frame in the live view and fits what reaches its edges.
func _layout() -> void:
	offset = Game.frame_offset()
	var cover := Game.cover_rect(1.0)
	if _shade != null:
		_shade.position = cover.position
		_shade.size = cover.size
	# 16 units above the bottom edge (y 200 in a 216-unit view).
	_footer.position.y = Game.cover_rect().end.y - 16.0


func _process(_delta: float) -> void:
	if _guard > 0:
		_guard -= 1
		return
	if items.is_empty():
		return
	if Input.is_action_just_pressed("move_down"):
		selected = (selected + 1) % items.size()
		_sfx("menu_move")
		_refresh()
	elif Input.is_action_just_pressed("move_up"):
		selected = (selected - 1 + items.size()) % items.size()
		_sfx("menu_move")
		_refresh()
	elif items[selected].get("adjust", false) and (Input.is_action_just_pressed("move_left")
			or Input.is_action_just_pressed("move_right")):
		_sfx("menu_move")
		adjusted.emit(items[selected].id, -1 if Input.is_action_just_pressed("move_left") else 1)
	elif Input.is_action_just_pressed("confirm"):
		_sfx("menu_ok")
		chosen.emit(items[selected].id)
	elif Input.is_action_just_pressed("cancel"):
		_sfx("menu_back")
		cancelled.emit()


## Changes one item's text / note in place (e.g. an option value).
func update_item(id: String, text: String, note := "") -> void:
	for i in items.size():
		if items[i].id == id:
			items[i].text = text
			items[i].note = note
			if _rows[i][1] != null:
				_rows[i][1].text = note
	_refresh()


func _compact() -> bool:
	return items.size() > ROOMY_MAX or _split()


func _split() -> bool:
	return layout == "split"


func _refresh() -> void:
	if _compact():
		_top = clampi(_top, selected - COMPACT_ROWS + 1, selected)
		_top = clampi(_top, 0, maxi(items.size() - COMPACT_ROWS, 0))
	for i in _rows.size():
		var on := i == selected
		var row: Label = _rows[i][0]
		row.add_theme_color_override("font_color", C_ACCENT if on else C_TEXT)
		row.text = ("▶ " if on else "") + items[i].text
		if _compact():
			var vis := i - _top
			row.visible = vis >= 0 and vis < COMPACT_ROWS
			row.position = Vector2(0, 72 + vis * COMPACT_STEP)
			if _split():
				row.position = Vector2(SPLIT_X, SPLIT_Y + vis * COMPACT_STEP)
				row.size.x = SPLIT_W
				row.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	if _split():
		_cursor.position = Vector2(SPLIT_X - 4, SPLIT_Y + 1 + (selected - _top) * COMPACT_STEP)
		_cursor.size.x = SPLIT_W + 4
	if _compact():
		if not _split():
			_cursor.position = Vector2(42, 73 + (selected - _top) * COMPACT_STEP)
		_detail.text = items[selected].get("note", "")
		_more_up.visible = _top > 0
		_more_down.visible = _top + COMPACT_ROWS < items.size()
	else:
		_cursor.position = Vector2(42, 79 + selected * 22)
	highlighted.emit(selected)


func _sfx(name: String) -> void:
	var audio := get_node_or_null("/root/Audio")
	if audio != null:
		audio.sfx(name)


func _label(text: String, size: int, pos: Vector2, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.position = pos
	l.size = Vector2(384, size + 6)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color("0a1326"))
	l.add_theme_constant_override("outline_size", 3)
	add_child(l)
	return l
