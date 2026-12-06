extends Node2D
## Title screen: IX, SABLE and ECHO standing on an orbital platform edge at the
## lower left, in their idle animations (sprite visuals driven by puppets).
## Lives in the menu's CanvasLayer (design-frame coordinates, the frame centred in the
## live view): the ledge rests on the bottom edge of the view and its tiles run down
## to it and out past its left edge, whatever the view's size (Game.view_changed).

const SpriteVisual = preload("res://scripts/player/sprite_visual.gd")
const PreviewPuppet = preload("res://scripts/player/preview_puppet.gd")
const Level = preload("res://scripts/level/level.gd")

## Height of the ledge's top above the bottom edge of the view (y 196 in 216).
const LEDGE_UP := 20.0
## Right end of the ledge (x, design frame) and the heroes along it.
const LEDGE_END := 120.0
const CAST := [["sable", 30.0, 1], ["ix", 58.0, 1], ["echo", 86.0, 1]]

var ledge_y := 196.0
var _puppets: Array = []
var _heroes: Array = []


func _ready() -> void:
	for c in CAST:
		var puppet := PreviewPuppet.new()
		puppet.shoot_pose_timer = 0.0
		puppet.facing = c[2]
		var v := SpriteVisual.new()
		v.player = puppet
		v.character = c[0]
		v.position = Vector2(c[1], ledge_y)
		add_child(v)
		_puppets.append(puppet)
		_heroes.append(v)
	_layout()
	Game.view_changed.connect(_layout)


func _process(delta: float) -> void:
	for p in _puppets:
		p.anim_time += delta


func _layout() -> void:
	ledge_y = Game.cover_rect().end.y - LEDGE_UP
	for i in _heroes.size():
		_heroes[i].position = Vector2(CAST[i][1], ledge_y)
	queue_redraw()


func _draw() -> void:
	# Platform edge from the training tileset: a lit top row, then plain rows down to
	# the bottom of the view; the right column shows the edge.
	var tex := Level.tileset("training")
	var cover := Game.cover_rect(1.0)
	var last := int(LEDGE_END / 16.0)  # column of the right edge (x 104..120)
	var first := mini(floori((cover.position.x + 8.0) / 16.0) - 1, 0)
	for col in range(first, last + 1):
		var x := col * 16.0 - 8.0
		var edge := 2 if col == last else 0
		draw_texture_rect_region(tex, Rect2(x, ledge_y, 16, 16),
				Rect2((1 | edge) * 16, (posmod(col, 3) == 1) as int * 16, 16, 16))
		var y := ledge_y + 16.0
		while y < cover.end.y:
			draw_texture_rect_region(tex, Rect2(x, y, 16, 16), Rect2(edge * 16, 0, 16, 16))
			y += 16.0
