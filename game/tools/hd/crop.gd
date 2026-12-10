extends SceneTree
## Crops captures at 100% (a full 2940-px frame is downscaled by any viewer, which hides
## blockiness) and builds side-by-side comparisons. Tools only.
##   godot --headless --path game -s res://tools/hd/crop.gd -- <in.png> <out.png> <x> <y> <w> <h> [scale]
##   godot --headless --path game -s res://tools/hd/crop.gd -- --pair <a.png> <b.png> <out.png> <x> <y> <w> <h>
##     (the same rect of two frames side by side, 8 px gap: before | after)
##   godot --headless --path game -s res://tools/hd/crop.gd -- --annotate <in.png> <out.png> "<marks>"
##     (draws reference marks for docs/hd: `m:x,y,n` a numbered marker, `a:x0,y0,x1,y1` an
##     arrow pointing at x1,y1, `b:x0,y0,x1,y1,n` a measurement bracket labelled n;
##     separated by `;`, in pixels of the image; the legend lives in HD_WORLD.md)
## x, y, w, h are image pixels; scale (default 1) enlarges with nearest filtering.

const MARK := Color("ff2fd0")
const MARK_INK := Color(0, 0, 0, 0.85)
## 3x5 digits, rows top to bottom, 3 bits each (MSB left).
const DIGITS := [[7, 5, 5, 5, 7], [2, 6, 2, 2, 7], [7, 1, 7, 4, 7], [7, 1, 7, 1, 7], [5, 5, 7, 1, 1],
		[7, 4, 7, 1, 7], [7, 4, 7, 5, 7], [7, 1, 2, 2, 2], [7, 5, 7, 5, 7], [7, 5, 7, 1, 7]]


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
	elif a.size() >= 4 and a[0] == "--annotate":
		var img := Image.load_from_file(a[1])
		img.convert(Image.FORMAT_RGBA8)
		for item in a[3].split(";", false):
			var kind := item.get_slice(":", 0)
			var v := Array(item.get_slice(":", 1).split(",")).map(func(t: String) -> int: return int(t))
			match kind:
				"m":
					_marker(img, Vector2i(v[0], v[1]), v[2])
				"a":
					_arrow(img, Vector2(v[0], v[1]), Vector2(v[2], v[3]))
				"b":
					_bracket(img, Vector2(v[0], v[1]), Vector2(v[2], v[3]), v[4])
		img.save_png(a[2])
	elif a.size() >= 6:
		var img := Image.load_from_file(a[0]).get_region(Rect2i(int(a[2]), int(a[3]), int(a[4]), int(a[5])))
		if a.size() >= 7 and float(a[6]) != 1.0:
			img.resize(int(img.get_width() * float(a[6])), int(img.get_height() * float(a[6])), Image.INTERPOLATE_NEAREST)
		img.save_png(a[1])
	else:
		printerr("usage: see the header of tools/hd/crop.gd")
	quit()


static func _dot(img: Image, p: Vector2i, r: int, c: Color) -> void:
	for y in range(-r, r + 1):
		for x in range(-r, r + 1):
			if x * x + y * y <= r * r:
				var q := p + Vector2i(x, y)
				if q.x >= 0 and q.y >= 0 and q.x < img.get_width() and q.y < img.get_height():
					img.set_pixelv(q, c)


static func _seg(img: Image, a: Vector2, b: Vector2, r: int, c: Color) -> void:
	var n := maxi(1, int(a.distance_to(b)))
	for i in n + 1:
		_dot(img, Vector2i(a.lerp(b, float(i) / n).round()), r, c)


static func _number(img: Image, at: Vector2i, n: int, c: Color, px := 4) -> void:
	var s := str(n)
	var x0 := at.x - (s.length() * 4 - 1) * px / 2
	for k in s.length():
		var rows: Array = DIGITS[int(s[k])]
		for ry in 5:
			for rx in 3:
				if int(rows[ry]) & (4 >> rx):
					for yy in px:
						for xx in px:
							var q := Vector2i(x0 + (k * 4 + rx) * px + xx, at.y - 5 * px / 2 + ry * px + yy)
							if q.x >= 0 and q.y >= 0 and q.x < img.get_width() and q.y < img.get_height():
								img.set_pixelv(q, c)


## Numbered disc: ink ring, magenta fill, black digits.
static func _marker(img: Image, p: Vector2i, n: int) -> void:
	_dot(img, p, 22, MARK_INK)
	_dot(img, p, 19, MARK)
	_number(img, p, n, Color.BLACK)


static func _arrow(img: Image, a: Vector2, b: Vector2) -> void:
	var d := (b - a).normalized()
	var side := d.orthogonal()
	for pass_i in 2:
		var r := 4 if pass_i == 0 else 2
		var c := MARK_INK if pass_i == 0 else MARK
		_seg(img, a, b, r, c)
		_seg(img, b, b - d * 22 + side * 12, r, c)
		_seg(img, b, b - d * 22 - side * 12, r, c)


## Measurement bracket from a to b with end ticks and a label beside its middle.
static func _bracket(img: Image, a: Vector2, b: Vector2, n: int) -> void:
	var d := (b - a).normalized()
	var side := d.orthogonal()
	for pass_i in 2:
		var r := 3 if pass_i == 0 else 1
		var c := MARK_INK if pass_i == 0 else MARK
		_seg(img, a, b, r, c)
		_seg(img, a - side * 10, a + side * 10, r, c)
		_seg(img, b - side * 10, b + side * 10, r, c)
	var mid := Vector2i(((a + b) * 0.5 + side * 30).round())
	_dot(img, mid, 16, MARK_INK)
	_dot(img, mid, 14, MARK)
	_number(img, mid, n, Color.BLACK, 3)
