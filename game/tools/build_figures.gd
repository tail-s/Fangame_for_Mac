extends SceneTree
## Draws the part-by-part 2x figures (tools/sprites/figures/) into tools/sprites/art/.
##   godot --headless --path game -s res://tools/build_figures.gd
## Then bake the sheets: res://tools/bake_characters.gd

func _init() -> void:
	preload("res://tools/sprites/figures/sable_figure.gd").build()
	preload("res://tools/sprites/figures/echo_figure.gd").build()
	quit()
