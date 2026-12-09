extends Node2D
## One block of map tiles drawn by level.gd. Splitting the map into blocks lets
## the renderer skip every block that is off screen (the whole map as a single
## canvas item sent thousands of draw calls per frame).

var level: Node2D
## Tile rectangle this block draws.
var cells := Rect2i()
## A back-layer block (E2: back wall, props, kill-zone void), drawn behind the tiles.
var back := false


func _draw() -> void:
	if back:
		level.draw_back(self, cells)
	else:
		level.draw_cells(self, cells)
