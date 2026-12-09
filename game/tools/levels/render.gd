extends RefCounted
## Picture of what the validator computed for one stage (validate_levels.gd --png=<dir>):
## the grid at SCALE px per cell, BASIC_MIN-reached stand cells, the required route,
## capsules and tanks, checkpoints, soft-locked cells and exclusion witnesses.

const Glyphs = preload("res://tools/levels/glyphs.gd")
const SCALE := 6

const C_SOLID := Color("26324a")
const C_AIR := Color("dfe6ee")
const C_LETHAL := Color("d8404f")
const C_ZONE := {"water": Color("9cc7f0"), "lowg": Color("c9b4f2"), "lift": Color("a6ece6")}
const C_REACHED := Color("8fd694")
const C_ROUTE := Color("e8562a")
const C_CAPSULE := Color("f2c037")
const C_TANK := Color("f28fb0")
const C_CHECKPOINT := Color("2a7fe8")
const C_SOFTLOCK := Color("c02cc4")
const C_COVER := Color(0.1, 0.1, 0.1, 0.35)


static func render(ck, path: String) -> bool:
	var pl = ck.planner_for({})
	var lay = pl.lay
	var img := Image.create(lay.width * SCALE, lay.height * SCALE, false, Image.FORMAT_RGBA8)
	for y in lay.height:
		for x in lay.width:
			var g: String = lay.g(x, y)
			var c := C_AIR
			match Glyphs.role(g):
				"solid", "cracked", "gate", "crumble":
					c = C_SOLID if g != "x" else C_SOLID.lightened(0.25)
				"lethal":
					c = C_LETHAL
				"zone":
					c = C_ZONE[Glyphs.kind(g)]
				"oneway", "holo", "mover":
					c = C_SOLID.lightened(0.45)
			_fill(img, x, y, c, 1.0)
	if ck.required.has("BEFORE"):
		var res: Dictionary = ck.required.BEFORE.res
		for s in pl.reached_stands(res):
			if s[1] == 0:
				_fill(img, s[0].x, s[0].y, C_REACHED, 0.55)
		var prev = null
		for e in ck.required.BEFORE.route:
			if e.has("to"):
				if prev != null:
					_line(img, prev, e.to, C_ROUTE)
				prev = e.to
	for y in lay.height:
		for x in lay.width:
			if lay.covered(x, y):
				_fill(img, x, y, C_COVER, 1.0)
	for d in Glyphs.CAPSULE_HALF:
		for c in lay.cells_of(d):
			_dot(img, c, C_CAPSULE)
	for c in lay.cells_of("+"):
		_dot(img, c, C_TANK)
	for c in lay.cells_of("C"):
		_dot(img, c, C_CHECKPOINT)
	for sl in ck.report.get("softlock", []):
		if sl.get("layout", "") != "":
			continue
		for c in sl.cells:
			_fill(img, int(c[0]), int(c[1]), C_SOFTLOCK, 0.9)
	return img.save_png(path) == OK


static func _fill(img: Image, x: int, y: int, c: Color, a: float) -> void:
	for py in SCALE:
		for px in SCALE:
			var X := x * SCALE + px
			var Y := y * SCALE + py
			if a >= 1.0 and c.a >= 1.0:
				img.set_pixel(X, Y, c)
			else:
				img.set_pixel(X, Y, img.get_pixel(X, Y).lerp(Color(c.r, c.g, c.b), a * c.a))


static func _dot(img: Image, c: Vector2i, col: Color) -> void:
	for py in range(1, SCALE - 1):
		for px in range(1, SCALE - 1):
			img.set_pixel(c.x * SCALE + px, c.y * SCALE + py, col)


static func _line(img: Image, a: Vector2i, b: Vector2i, col: Color) -> void:
	var p0 := Vector2(a) * SCALE + Vector2.ONE * (SCALE / 2.0)
	var p1 := Vector2(b) * SCALE + Vector2.ONE * (SCALE / 2.0)
	var n := int(maxf(p0.distance_to(p1), 1.0))
	for i in n + 1:
		var p := p0.lerp(p1, float(i) / n)
		for dy in [-1, 0]:
			for dx in [-1, 0]:
				var X: int = int(p.x) + dx
				var Y: int = int(p.y) + dy
				if X >= 0 and Y >= 0 and X < img.get_width() and Y < img.get_height():
					img.set_pixel(X, Y, col)
