extends CanvasLayer
## Boss entrance (GDD §7-2): letterbox bars close in, a striped band slides across
## with the boss portrait (art/portraits/<id>.png), "WARNING" and the boss name,
## then everything slides away. Purely visual; frees itself (about 1.6 s).
## Drawn against the live view (redrawn every frame, so a resize mid-way is followed):
## the bars sit on its top and bottom edges, the band spans its width and slides by
## it, and the band's content keeps its place in the centred 384 x 216 design frame.

const Portrait = preload("res://scripts/ui/portrait.gd")
const C_BG := Color("0a1326")
const C_TEXT := Color("d7edf3")
const C_WARN := Color("e34f5b")
## Band top and height in the design frame (centred a little above the middle).
const BAND_Y := 70.0
const BAND_H := 60.0
const BARS := 18.0
const HOLD := 1.05

var boss_name := ""
var caption := ""
var portrait: Texture2D
var accent := Color("3de0ee")
var hidden := false

var _bars := 0.0
var _slide := 1.0
var _t := 0.0
var _canvas: Node2D


func _ready() -> void:
	layer = 15
	process_mode = Node.PROCESS_MODE_ALWAYS
	_canvas = Node2D.new()
	_canvas.draw.connect(_draw_cutin)
	add_child(_canvas)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(self, "_bars", 1.0, 0.18)
	tw.tween_property(self, "_slide", 0.0, 0.22).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.chain().tween_interval(HOLD)
	tw.chain().tween_property(self, "_slide", -1.0, 0.2).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	tw.parallel().tween_property(self, "_bars", 0.0, 0.25)
	tw.chain().tween_callback(queue_free)


func _process(delta: float) -> void:
	_t += delta
	_canvas.queue_redraw()


func _draw_cutin() -> void:
	var c := _canvas
	var view := Game.view_size()
	var frame := Game.frame_offset()
	# Letterbox on the view's own edges.
	var bh := BARS * _bars
	c.draw_rect(Rect2(-1, -1, view.x + 2, bh + 1), Color.BLACK)
	c.draw_rect(Rect2(-1, view.y - bh, view.x + 2, bh + 1), Color.BLACK)
	var ox := _slide * (view.x + 2.0)
	var top := frame.y + BAND_Y
	# Band with moving diagonal stripes, across the whole view.
	var band := Rect2(ox - 1, top, view.x + 2, BAND_H)
	c.draw_rect(band, Color(C_BG, 0.92))
	var stripe := Color(accent, 0.12)
	var shift := fmod(_t * 60.0, 16.0)
	for k in range(-2, ceili(view.x / 16.0) + 4):
		var x := ox + k * 16.0 - shift
		c.draw_colored_polygon(PackedVector2Array([Vector2(x, top), Vector2(x + 6, top),
				Vector2(x + 6 - BAND_H * 0.5, top + BAND_H), Vector2(x - BAND_H * 0.5, top + BAND_H)]), stripe)
	c.draw_rect(Rect2(ox - 1, top, view.x + 2, 2), accent)
	c.draw_rect(Rect2(ox - 1, top + BAND_H - 2, view.x + 2, 2), accent)
	# Portrait and text where the design frame has them.
	var left := ox + frame.x
	var pr := Rect2(left + 14, top + 2, 80, 56)
	if portrait != null:
		c.draw_texture_rect(Portrait.display(portrait), pr, false)
	c.draw_rect(pr, accent, false, 1.0)
	var font := ThemeDB.fallback_font
	var warn := "!! UNKNOWN SIGNAL !!" if hidden else "WARNING"
	if int(_t * 8.0) % 2 == 0 or _slide != 0.0:
		_text(font, Vector2(left + 106, top + 16), warn, 9, C_WARN)
	_text(font, Vector2(left + 106, top + 38), boss_name, 18, C_TEXT)
	_text(font, Vector2(left + 106, top + 53), caption, 8, Color(accent, 0.95))


func _text(font: Font, pos: Vector2, s: String, size: int, col: Color) -> void:
	_canvas.draw_string_outline(font, pos, s, HORIZONTAL_ALIGNMENT_LEFT, 270, size, 4, C_BG)
	_canvas.draw_string(font, pos, s, HORIZONTAL_ALIGNMENT_LEFT, 270, size, col)
