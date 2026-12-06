extends SceneTree
## Registration of the native sheet figures against the phase 15 2x drawings (one-off:
## its results are recorded in ix_spec.gd as "from_2x" and in the native coordinates
## that were carried over).
##   godot --headless --path game -s res://tools/sprites/trace/register.gd -- \
##       --sheet=/abs/sheet6.png --old=/abs/dir [--armor=brave] [--dump] [--look=/abs/dir]
## `--old` holds the phase 15 art, ix_<armor>.png and ix_<armor>.json as of commit
## 60af2a7 (git show 60af2a7:game/tools/sprites/art/ix_brave.png > dir/ix_brave.png).
##
## The 2x drawing was the sheet figure scaled down by one factor, so a 2x canvas point
## c maps to the native canvas point  c * scale + offset.  For every candidate the
## native figure is box-averaged into the 2x texel grid and compared with the 2x art
## below the head (the head was redrawn in phase 15); the best match wins. Printed:
## scale, offset, density (= 2 * scale: native texels per world unit at the present
## world size) and the residual (mean absolute difference per channel, 0..255), and
## with --dump the 2x JSON carried over to native canvas coordinates. --look writes
## reg_<armor>.png: the 2x art, the native figure averaged into its grid and their
## difference side by side (x4).

const Extract = preload("res://tools/sprites/trace/extract.gd")
const Spec = preload("res://tools/sprites/trace/ix_spec.gd")

var _w := 0
var _h := 0
var _sum: Array[PackedFloat64Array] = []  # integral images of premultiplied r, g, b and of a
var _tex: Array = []  # compared 2x texels: [cx, cy, r, g, b, a] (premultiplied, 0..1)


func _init() -> void:
	var sheet_path := ""
	var old_dir := ""
	var only := ""
	var dump := false
	var look := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--sheet="):
			sheet_path = a.substr(8)
		elif a.begins_with("--old="):
			old_dir = a.substr(6)
		elif a.begins_with("--armor="):
			only = a.substr(8)
		elif a == "--dump":
			dump = true
		elif a.begins_with("--look="):
			look = a.substr(7)
	if sheet_path == "" or old_dir == "":
		print("usage: register.gd -- --sheet=/abs/sheet6.png --old=/abs/dir [--armor=name] [--dump]")
		quit(1)
		return
	var sheet := Image.load_from_file(sheet_path)
	for armor in Spec.ARMORS:
		if only != "" and only != armor:
			continue
		_register(sheet, old_dir, armor, dump, look)
	quit()


func _register(sheet: Image, old_dir: String, armor: String, dump: bool, look: String) -> void:
	var fig: Dictionary = Spec.FIGURES[armor]
	var p: Array = fig.panel
	var native: Image = Extract.figure(sheet, Rect2i(p[0], p[1], p[2], p[3]), fig.get("extract", {})).img
	var old := Image.load_from_file(old_dir.path_join("ix_%s.png" % armor))
	old.convert(Image.FORMAT_RGBA8)
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(old_dir.path_join("ix_%s.json" % armor)))
	_integrate(native)
	# Compared texels: every 2x texel below the chin.
	var y_from := int(data.head_at[1]) + 2
	_tex = []
	var box := Rect2i()
	for cy in range(y_from, old.get_height()):
		for cx in old.get_width():
			var c := old.get_pixel(cx, cy)
			_tex.append([cx, cy, c.r * c.a, c.g * c.a, c.b * c.a, c.a])
			if c.a > 0.5:
				box = Rect2i(cx, cy, 1, 1) if box.size.x == 0 else box.expand(Vector2i(cx, cy))
	var nbox := native.get_used_rect()
	# Coarse: every scale, offsets round the guess that puts the feet on the feet.
	var best := [INF, 3.2, 0.0, 0.0]
	var s := 2.6
	while s <= 4.6:
		var gx := nbox.position.x + nbox.size.x * 0.5 - s * (box.position.x + box.size.x * 0.5)
		var gy := float(nbox.end.y) - s * float(box.end.y + 1)
		for iy in range(-5, 6):
			for ix in range(-5, 6):
				var e := _error(s, gx + ix * 3.0, gy + iy * 3.0, 3)
				if e < best[0]:
					best = [e, s, gx + ix * 3.0, gy + iy * 3.0]
		s += 0.04
	# Fine: coordinate descent with shrinking steps on all texels.
	best[0] = _error(best[1], best[2], best[3], 1)
	for step in [[0.02, 1.0], [0.01, 0.5], [0.004, 0.25], [0.002, 0.1], [0.001, 0.05]]:
		var moved := true
		while moved:
			moved = false
			for d in [[step[0], 0.0, 0.0], [-step[0], 0.0, 0.0], [0.0, step[1], 0.0], [0.0, -step[1], 0.0],
					[0.0, 0.0, step[1]], [0.0, 0.0, -step[1]]]:
				var e := _error(best[1] + d[0], best[2] + d[1], best[3] + d[2], 1)
				if e < best[0] - 1e-9:
					best = [e, best[1] + d[0], best[2] + d[1], best[3] + d[2]]
					moved = true
	var sc: float = best[1]
	var off := Vector2(best[2], best[3])
	print("%s: scale %.3f offset (%.2f, %.2f) density %.2f residual %.2f / 255 over %d texels" % [armor, sc, off.x, off.y,
			sc * 2.0, best[0] * 255.0, _tex.size()])
	print("   residual at scale -0.1 / +0.1: %.2f / %.2f, at offset +2 px: %.2f (how sharp the match is)" % [
			_error(sc - 0.1, off.x, off.y, 1) * 255.0, _error(sc + 0.1, off.x, off.y, 1) * 255.0,
			_error(sc, off.x + 2.0, off.y, 1) * 255.0])
	if dump:
		_dump(armor, data, sc, off)
	if look != "":
		_look(old, sc, off, y_from).save_png(look.path_join("reg_%s.png" % armor))


## The 2x art, the native figure in the 2x grid and their difference, side by side.
func _look(old: Image, sc: float, off: Vector2, y_from: int) -> Image:
	var w := old.get_width()
	var h := old.get_height()
	var out := Image.create(w * 3 + 2, h, false, Image.FORMAT_RGBA8)
	out.fill(Color(0.6, 0.6, 0.6))
	for cy in h:
		for cx in w:
			var c := old.get_pixel(cx, cy)
			var x0 := cx * sc + off.x
			var y0 := cy * sc + off.y
			var v := [0.0, 0.0, 0.0, 0.0]
			for k in 4:
				v[k] = (_at(k, x0 + sc, y0 + sc) - _at(k, x0, y0 + sc) - _at(k, x0 + sc, y0) + _at(k, x0, y0)) / (sc * sc)
			var bg := Color(0.6, 0.6, 0.6)
			out.set_pixel(cx, cy, bg.lerp(Color(c.r, c.g, c.b), c.a))
			out.set_pixel(w + 1 + cx, cy, Color(bg.r * (1.0 - v[3]) + v[0], bg.g * (1.0 - v[3]) + v[1], bg.b * (1.0 - v[3]) + v[2]))
			var d: float = (absf(v[0] - c.r * c.a) + absf(v[1] - c.g * c.a) + absf(v[2] - c.b * c.a) + absf(v[3] - c.a)) * 0.5
			out.set_pixel(2 * w + 2 + cx, cy, Color(d, d, d) if cy >= y_from else Color(0.2, 0.0, 0.0))
	out.resize(out.get_width() * 4, out.get_height() * 4, Image.INTERPOLATE_NEAREST)
	return out


## Integral images of the native figure (premultiplied r, g, b and alpha, 0..1).
func _integrate(img: Image) -> void:
	_w = img.get_width()
	_h = img.get_height()
	var px := img.get_data()
	_sum = []
	for c in 4:
		var t := PackedFloat64Array()
		t.resize((_w + 1) * (_h + 1))
		t.fill(0.0)
		_sum.append(t)
	for y in _h:
		var row := [0.0, 0.0, 0.0, 0.0]
		for x in _w:
			var i := (y * _w + x) * 4
			var a := px[i + 3] / 255.0
			row[0] += px[i] / 255.0 * a
			row[1] += px[i + 1] / 255.0 * a
			row[2] += px[i + 2] / 255.0 * a
			row[3] += a
			for c in 4:
				_sum[c][(y + 1) * (_w + 1) + x + 1] = _sum[c][y * (_w + 1) + x + 1] + row[c]


## Integral image `c` at a fractional corner (bilinear: exact for box sums).
func _at(c: int, x: float, y: float) -> float:
	x = clampf(x, 0.0, float(_w))
	y = clampf(y, 0.0, float(_h))
	var x0 := mini(int(x), _w - 1)
	var y0 := mini(int(y), _h - 1)
	var fx := x - x0
	var fy := y - y0
	var t: PackedFloat64Array = _sum[c]
	var i := y0 * (_w + 1) + x0
	return lerpf(lerpf(t[i], t[i + 1], fx), lerpf(t[i + _w + 1], t[i + _w + 2], fx), fy)


## Mean absolute difference (per channel, 0..1) between the 2x art and the native
## figure averaged into the 2x texel grid under  native = texel * s + (tx, ty).
func _error(s: float, tx: float, ty: float, stride: int) -> float:
	var total := 0.0
	var count := 0
	var area := s * s
	for ti in range(0, _tex.size(), stride):
		var t: Array = _tex[ti]
		var x0: float = t[0] * s + tx
		var y0: float = t[1] * s + ty
		for c in 4:
			var v := (_at(c, x0 + s, y0 + s) - _at(c, x0, y0 + s) - _at(c, x0 + s, y0) + _at(c, x0, y0)) / area
			total += absf(v - float(t[2 + c]))
		count += 4
	return total / maxf(count, 1.0)


## The 2x JSON carried over to native canvas coordinates, as text for ix_spec.gd.
func _dump(armor: String, data: Dictionary, sc: float, off: Vector2) -> void:
	var out := {"from_2x": {"scale": snappedf(sc, 0.001), "offset": [snappedf(off.x, 0.01), snappedf(off.y, 0.01)]}}
	out["ground"] = snappedf(float(data.ground) * sc + off.y, 0.1)
	var joints := {}
	for k in data.joints:
		joints[k] = _pt(data.joints[k], sc, off)
	out["joints"] = joints
	out["head_at"] = _pt(data.head_at, sc, off)
	if data.has("muzzle"):
		out["muzzle"] = _pt(data.muzzle, sc, off)
	if data.has("rigid"):
		out["rigid"] = data.rigid
	var outlines := []
	for entry in data.get("polys", []):
		if typeof(entry[1]) == TYPE_DICTIONARY:
			# The pasted 2x head: only its box is of use.
			var m: Dictionary = entry[1]
			var wide := 0
			for row in m.rows:
				wide = maxi(wide, row.length())
			var a := _pt(m.at, sc, off)
			out["old_head_box"] = [a[0], a[1], snappedf(wide * sc, 0.1), snappedf(m.rows.size() * sc, 0.1)]
			continue
		var e := [entry[0], _poly(entry[1], sc, off)]
		if entry.size() > 2:
			e.append(entry[2])
		outlines.append(e)
	out["outlines"] = outlines
	var acc := {}
	for name in data.get("accessories", {}):
		var a: Dictionary = data.accessories[name].duplicate()
		a["hinge"] = _pt(a.hinge, sc, off)
		if a.has("fill"):
			a["fill"] = _poly(a.fill, sc, off)
		acc[name] = a
	out["accessories"] = acc
	print(JSON.stringify(out, "", false))


static func _pt(p: Array, sc: float, off: Vector2) -> Array:
	return [snappedf(float(p[0]) * sc + off.x, 0.1), snappedf(float(p[1]) * sc + off.y, 0.1)]


static func _poly(pts: Array, sc: float, off: Vector2) -> Array:
	var out := []
	for p in pts:
		out.append(_pt(p, sc, off))
	return out
