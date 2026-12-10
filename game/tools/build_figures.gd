extends SceneTree
## Draws the part-by-part figures of SABLE and ECHO (tools/sprites/figures/) at
## density 6 (texels per world unit), and the hidden boss ECLIPSE at density 8 (two
## drawings, eclipse and eclipse_limit), into tools/sprites/art/:
##   <name>_parts.png  every part on its own full canvas, side by side
##   <name>.png        the composite (look-dev)
##   <name>.json       joints, ground, hinges, head_at in texels, parts, density
##   godot --headless --path game -s res://tools/build_figures.gd
## The rig exporter turns these into the runtime part atlases. (The old frame-sheet
## bake, tools/bake_characters.gd, expects 2 texels per unit and cannot use them.)

func _init() -> void:
	var t0 := Time.get_ticks_msec()
	preload("res://tools/sprites/figures/sable_figure.gd").build()
	preload("res://tools/sprites/figures/echo_figure.gd").build()
	preload("res://tools/sprites/figures/eclipse_figure.gd").build()
	print("figures built in %.1f s" % ((Time.get_ticks_msec() - t0) / 1000.0))
	quit()
