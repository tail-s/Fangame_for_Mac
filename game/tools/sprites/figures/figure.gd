extends RefCounted
## Builds a high-resolution standing drawing part by part (SABLE and ECHO; phase 17).
## A figure script draws every part with the HdRaster shapes (anti-aliased, cel
## shaded, selective outline) on its own canvas. All coordinates are DESIGN units:
## the 2x canvases the figures were first drawn on (2 per world unit). They are
## rendered at UNIT texels per design unit, i.e. DENSITY texels per world unit.
## save() writes
##   art/<name>_parts.png  every part on its own full canvas, side by side, in the
##                         order of "parts"
##   art/<name>.png        all parts composited (look-dev)
##   art/<name>.json       ground, joints, head_at, accessory hinges (all in OUTPUT
##                         texels), parts, accessories, density, canvas
## and the rig exporter poses the parts for every animation frame.

const HdRaster = preload("res://tools/sprites/hd_raster.gd")

## Design units per world unit (the pose space of rig.gd / anims.gd), the default
## texels per design unit, and the density that gives (texels per world unit).
const DESIGN_PER_WORLD := 2.0
const UNIT := 3.0
const DENSITY := UNIT * DESIGN_PER_WORLD

## Canvas size and ground row in design units.
var w := 0.0
var h := 0.0
var ground := 0.0
var unit := UNIT
var joints := {}
var accessories := {}
var head_at := Vector2.ZERO
var outline := Color("0b0f20")
## part name -> HdRaster, in drawing order
var _parts := {}
var _order := []
var r: HdRaster


func _init(width: float, height: float, ground_row: float, texels_per_unit := UNIT) -> void:
	w = width
	h = height
	ground = ground_row
	unit = texels_per_unit


## Starts (or continues) drawing on `name`'s canvas.
func part(name: String) -> HdRaster:
	if not _parts.has(name):
		var nr := HdRaster.new(w, h, unit)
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


## Control points given relative to `o` ([x, y] or [x, y, 1] for a corner) moved to
## canvas coordinates; handy for a head drawn around its face origin.
static func rel(o: Vector2, pts: Array) -> Array:
	var out := []
	for p in pts:
		if typeof(p) == TYPE_VECTOR2:
			out.append(o + p)
		elif (p as Array).size() > 2:
			out.append([o.x + p[0], o.y + p[1], p[2]])
		else:
			out.append([o.x + p[0], o.y + p[1]])
	return out


static func _pv(pts) -> PackedVector2Array:
	if typeof(pts) == TYPE_PACKED_VECTOR2_ARRAY:
		return pts
	var pv := PackedVector2Array()
	for p in pts:
		pv.append(p if typeof(p) == TYPE_VECTOR2 else Vector2(p[0], p[1]))
	return pv


## Shaded polygon; see HdRaster.poly for the options.
func poly(pts, rp: Array, opts := {}) -> void:
	r.poly(_pv(pts), rp, opts)


## Shaded shape with a curved outline through the control points ([x, y, 1] = corner).
func curve(pts: Array, rp: Array, opts := {}) -> void:
	r.poly(HdRaster.smooth(pts, true, int(opts.get("steps", 5))), rp, opts)


func limb(a: Vector2, b: Vector2, wa: float, wb: float, rp: Array, opts := {}) -> void:
	r.limb(a, b, wa, wb, rp, opts)


func ellipse(c: Vector2, rx: float, ry: float, angle: float, rp: Array, opts := {}) -> void:
	r.ellipse(c, rx, ry, angle, rp, opts)


## Flat disc (gem glints, rivets); radius in design units.
func dot(p: Vector2, col: String, radius := 0.5) -> void:
	r.dot(p, Color(col), radius)


## Line of one colour over what is already drawn (panel lines, seams). `width` is a
## number or one width per point.
func stroke(pts, width, col, opts := {}) -> void:
	r.stroke(_pv(pts), width, Color(col), opts)


## Flat tone over what is already drawn, never past it (cast shadows, sheen).
func shade(pts, col, opts := {}) -> void:
	var o := opts.duplicate()
	o["atop"] = true
	r.flat(_pv(pts), Color(col), o)


## Seam lines across a limb from a to b (widths as in limb()) at the given fractions
## of its length: flexible joints, cuffs, armour segments.
func rings(a: Vector2, b: Vector2, wa: float, wb: float, at: Array, col, width := 0.35) -> void:
	var dir := (b - a).normalized()
	var n := Vector2(-dir.y, dir.x)
	for t in at:
		var c := a.lerp(b, t)
		var hw := lerpf(wa, wb, t) * 0.5
		stroke([c - n * hw, c + n * hw], width, col)


## Clenched fist at `c`: `d` is the direction the forearm points, rx / ry the radii
## along and across it. Finger gaps at the far end and the thumb folded over the front.
func fist(c: Vector2, d: Vector2, rx: float, ry: float, rp: Array) -> void:
	var n := Vector2(-d.y, d.x)
	if n.x < 0.0:
		n = -n  # towards the front: the figures face right
	ellipse(c, rx, ry, d.angle(), rp)
	for k in [-0.38, 0.12]:
		stroke([c + d * rx * 0.45 + n * ry * k, c + d * rx * 0.92 + n * ry * k], [0.2, 0.34], rp[0])
	ellipse(c + d * rx * 0.05 + n * ry * 0.55, rx * 0.6, ry * 0.34, d.angle() + 0.2, rp, {"bevel": 0.4, "line_w": 0.32})


## Writes the art files under res://tools/sprites/art/.
func save(name: String, layer_order: Array, layer_parts: Dictionary) -> void:
	var imgs := {}
	for n in _order:
		var pr: HdRaster = _parts[n]
		pr.finish(outline)
		imgs[n] = pr.img
	var cw: int = (_parts[_order[0]] as HdRaster).w
	var ch: int = (_parts[_order[0]] as HdRaster).h
	var atlas := Image.create(cw * _order.size(), ch, false, Image.FORMAT_RGBA8)
	atlas.fill(Color(0, 0, 0, 0))
	for i in _order.size():
		atlas.blit_rect(imgs[_order[i]], Rect2i(0, 0, cw, ch), Vector2i(i * cw, 0))
	var dir := ProjectSettings.globalize_path("res://tools/sprites/art/")
	atlas.save_png(dir.path_join(name + "_parts.png"))
	# Composite in the order the model draws the layers.
	var comp := Image.create(cw, ch, false, Image.FORMAT_RGBA8)
	comp.fill(Color(0, 0, 0, 0))
	for layer in layer_order:
		for n in layer_parts[layer]:
			if imgs.has(n):
				comp.blend_rect(imgs[n], Rect2i(0, 0, cw, ch), Vector2i.ZERO)
	comp.save_png(dir.path_join(name + ".png"))
	# Everything positional goes out in texels of the atlas.
	var js := {}
	for k in joints:
		js[k] = [joints[k].x * unit, joints[k].y * unit]
	var acc := {}
	for k in accessories:
		var a: Dictionary = (accessories[k] as Dictionary).duplicate(true)
		if a.has("hinge"):
			a["hinge"] = [a.hinge[0] * unit, a.hinge[1] * unit]
		acc[k] = a
	var density := unit * DESIGN_PER_WORLD
	var data := {"density": density, "canvas": [cw, ch], "ground": ground * unit, "joints": js,
			"head_at": [head_at.x * unit, head_at.y * unit], "parts": _order, "accessories": acc}
	var f := FileAccess.open(dir.path_join(name + ".json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(data, " "))
	f.close()
	print("%s: %dx%d texels, %d parts, density %.1f" % [name, cw, ch, _order.size(), density])
