extends RefCounted
## HD WORLD drawing of a level's devices and hazards that level.gd draws itself (track
## T2 owns this file): spikes in all four orientations now; gates, mirrors and water
## have their seams ready (level.gd already calls them behind `_hd`): each returns
## false = "not converted, draw the 1x art", and T2 makes it draw and return true. T2
## never edits level.gd. Device NODES (gate.gd, laser.gd, switch.gd, ...) draw themselves
## and are T2's too.

const HdTex = preload("res://scripts/hd/hd_tex.gd")

const TILE := 16

var lv: Node2D


func _init(level: Node2D) -> void:
	lv = level


## Spikes: the baked HD cell (blades up from a hazard-striped plinth on the cell's
## bottom edge), turned so the plinth sits on the solid the strip is attached to.
func draw_spikes(ci: CanvasItem, pos: Vector2, side: Vector2i) -> void:
	var tex := HdTex.get_tex("res://art/hd/devices/spikes.png")
	var angle: float = {Vector2i.DOWN: 0.0, Vector2i.UP: PI, Vector2i.LEFT: PI * 0.5, Vector2i.RIGHT: -PI * 0.5}[side]
	ci.draw_set_transform(pos + Vector2(TILE, TILE) / 2.0, angle)
	ci.draw_texture_rect_region(tex, Rect2(-Vector2(TILE, TILE) / 2.0, Vector2(TILE, TILE)), HdTex.cell_src(0, 0))
	ci.draw_set_transform(Vector2.ZERO)


## Sealed gate cell (level.gd _draw_gate). T2: draw it and return true.
func draw_gate(_ci: CanvasItem, _x: int, _y: int, _pos: Vector2) -> bool:
	return false


## Reflector mirror cell (level.gd _draw_mirror). T2: draw it and return true.
func draw_mirror(_ci: CanvasItem, _pos: Vector2, _slash: bool) -> bool:
	return false


## Water cell (level.gd _draw_water; `lv.cell(x, y - 1) != "~"` is the surface).
## T2: draw it and return true.
func draw_water(_ci: CanvasItem, _x: int, _y: int, _pos: Vector2) -> bool:
	return false
