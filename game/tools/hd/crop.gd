extends SceneTree
## Crops captures at 100% (a full 2940-px frame is downscaled by any viewer, which hides
## blockiness) and builds side-by-side comparisons. Tools only.
##   godot --headless --path game -s res://tools/hd/crop.gd -- <in.png> <out.png> <x> <y> <w> <h> [scale]
##   godot --headless --path game -s res://tools/hd/crop.gd -- --pair <a.png> <b.png> <out.png> <x> <y> <w> <h>
##     (the same rect of two frames side by side, 8 px gap: before | after)
## x, y, w, h are image pixels; scale (default 1) enlarges with nearest filtering.


func _init() -> void:
	var a := OS.get_cmdline_user_args()
	if a.size() >= 8 and a[0] == "--pair":
		var r := Rect2i(int(a[4]), int(a[5]), int(a[6]), int(a[7]))
		var left := Image.load_from_file(a[1]).get_region(r)
		var right := Image.load_from_file(a[2]).get_region(r)
		var out := Image.create(r.size.x * 2 + 8, r.size.y, false, Image.FORMAT_RGBA8)
		out.fill(Color.WHITE)
		left.convert(Image.FORMAT_RGBA8)
		right.convert(Image.FORMAT_RGBA8)
		out.blit_rect(left, Rect2i(Vector2i.ZERO, r.size), Vector2i.ZERO)
		out.blit_rect(right, Rect2i(Vector2i.ZERO, r.size), Vector2i(r.size.x + 8, 0))
		out.save_png(a[3])
	elif a.size() >= 6:
		var img := Image.load_from_file(a[0]).get_region(Rect2i(int(a[2]), int(a[3]), int(a[4]), int(a[5])))
		if a.size() >= 7 and float(a[6]) != 1.0:
			img.resize(int(img.get_width() * float(a[6])), int(img.get_height() * float(a[6])), Image.INTERPOLATE_NEAREST)
		img.save_png(a[1])
	else:
		printerr("usage: see the header of tools/hd/crop.gd")
	quit()
