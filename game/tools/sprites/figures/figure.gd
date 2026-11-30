extends RefCounted
## Builds a 2x standing drawing part by part (phase 15 remodel of SABLE and ECHO).
## A figure script draws every part with the Raster shapes (shaded, selective
## outline) or a hand-drawn pixel grid (the head) on its own canvas; save() writes
##   art/<name>_parts.png  the parts side by side (cutout.gd setup_parts)
##   art/<name>.png        all parts composited (look-dev, HUD)
##   art/<name>.json       joints, ground, parts, accessories, head_at
## and cutout_model.gd re-poses the parts for every animation frame, like IX.

const Raster = preload("res://tools/sprites/raster.gd")
const Cutout = preload("res://tools/sprites/cutout.gd")

var w := 0
var h := 0
var ground := 0
var joints := {}
var accessories := {}
var head_at := Vector2.ZERO
var outline := Color("0b0f20")
## part name -> Raster, in drawing order
var _parts := {}
var _order := []
var r: Raster


func _init(width: int, height: int, ground_row: int) -> void:
	w = width
	h = height
	ground = ground_row


## Starts (or continues) drawing on `name`'s canvas.
func part(name: String) -> Raster:
	if not _parts.has(name):
		var nr := Raster.new(w, h)
		nr.selout = true
		_parts[name] = nr
		_order.append(name)
	r = _parts[name]
	return r


func J(name: String) -> Vector2:
	return joints[name]


## Custom 5-tone ramp [line, shadow, base, light, highlight] from hex strings.
static func ramp(tones: Array) -> Array:
	var out := []
	for t in tones:
		out.append(Color(t))
	return out


## Ramp darkened for the far side of the body.
static func far(rp: Array, amount := 0.22) -> Array:
	var out := []
	for c in rp:
		out.append((c as Color).darkened(amount))
	return out


func poly(pts: Array, rp: Array, opts := {}) -> void:
	var pv := PackedVector2Array()
	for p in pts:
		pv.append(p if typeof(p) == TYPE_VECTOR2 else Vector2(p[0], p[1]))
	r.poly(pv, rp, opts)


func limb(a: Vector2, b: Vector2, wa: float, wb: float, rp: Array, opts := {}) -> void:
	r.limb(a, b, wa, wb, rp, opts)


func ellipse(c: Vector2, rx: float, ry: float, angle: float, rp: Array, opts := {}) -> void:
	r.ellipse(c, rx, ry, angle, rp, opts)


## Hand-drawn grid (rows of palette keys) with cell `anchor` on `at`.
func grid(rows: Array, pal: Dictionary, at: Vector2, anchor: Vector2i, line = null) -> void:
	var cp := {}
	for k in pal:
		cp[k] = Color(pal[k])
	r.stamp(rows, cp, at, anchor, {"line": line})


func dot(p: Vector2, col: String) -> void:
	r.dot(p, Color(col))


## Writes the art files under res://tools/sprites/art/.
func save(name: String, layer_order: Array, layer_parts: Dictionary) -> void:
	var imgs := {}
	for n in _order:
		var pr: Raster = _parts[n]
		pr.finish(outline)
		imgs[n] = pr.img
	var atlas := Image.create(w * _order.size(), h, false, Image.FORMAT_RGBA8)
	atlas.fill(Color(0, 0, 0, 0))
	for i in _order.size():
		atlas.blit_rect(imgs[_order[i]], Rect2i(0, 0, w, h), Vector2i(i * w, 0))
	var dir := ProjectSettings.globalize_path("res://tools/sprites/art/")
	atlas.save_png(dir.path_join(name + "_parts.png"))
	# Composite in the order the model draws the layers.
	var comp := Image.create(w, h, false, Image.FORMAT_RGBA8)
	comp.fill(Color(0, 0, 0, 0))
	for layer in layer_order:
		for n in layer_parts[layer]:
			if imgs.has(n):
				comp.blend_rect(imgs[n], Rect2i(0, 0, w, h), Vector2i.ZERO)
	comp.save_png(dir.path_join(name + ".png"))
	var js := {}
	for k in joints:
		js[k] = [joints[k].x, joints[k].y]
	var data := {"ground": ground, "joints": js, "head_at": [head_at.x, head_at.y], "parts": _order,
			"accessories": accessories}
	var f := FileAccess.open(dir.path_join(name + ".json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(data, " "))
	f.close()
	print("%s: %dx%d, %d parts" % [name, w, h, _order.size()])
