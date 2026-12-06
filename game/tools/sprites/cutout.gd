extends RefCounted
## Cutout sprite rig (phase 15): a finished standing drawing of a character (a body
## sheet, `art/<name>.png`, with its joints and part outlines in `art/<name>.json`) is
## cut into parts and re-posed for every animation frame by rotating each part around
## its joint, so every frame keeps the drawing's own pixels.
##
## The game poses the parts at run time (tools/export_rigs.gd writes them as an atlas
## plus per-frame transforms); this file only cuts the drawing into parts. The old
## frame-sheet bake (draw_part) is still here for comparisons: its rotation is
## RotSprite-style, the part enlarged 4x with Scale2x twice (which rounds diagonal
## edges instead of blowing pixels up into blocks) and sampled per destination pixel.
## That 4x copy is only built when draw_part asks for it (see big_image()): it costs 16x the
## pixels in script loops, far too slow for high-density art.
##
## Joint names follow rig.gd: pelvis, neck, head, {n,f}_shoulder / _elbow / _hand /
## _hip / _knee / _ankle ("n" = near the viewer).
##
## Besides the ten body parts a drawing can carry accessories (cape, wings, shield,
## rifle, coat tails): each is a part of its own with a hinge point, drawn in one of
## the layers and moved by its owner's transform.

## Body parts: name, pivot joint, child joint, layer.
const PARTS := [
	["head", "neck", "head", "head"],
	["n_upper", "n_shoulder", "n_elbow", "near_arm"],
	["n_fore", "n_elbow", "n_hand", "near_arm"],
	["f_upper", "f_shoulder", "f_elbow", "far_arm"],
	["f_fore", "f_elbow", "f_hand", "far_arm"],
	["torso", "pelvis", "neck", "body"],
	["n_thigh", "n_hip", "n_knee", "near_leg"],
	["f_thigh", "f_hip", "f_knee", "far_leg"],
	["n_boot", "n_knee", "n_ankle", "near_leg"],
	["f_boot", "f_knee", "f_ankle", "far_leg"],
]
## Draw order of the body parts inside each layer (back to front).
const LAYER_PARTS := {
	"far_arm": ["f_fore", "f_upper"],
	"far_leg": ["f_thigh", "f_boot"],
	"body": ["torso"],
	"near_leg": ["n_thigh", "n_boot"],
	"head": ["head"],
	"near_arm": ["n_fore", "n_upper"],
}
## Pixels no outline claims go to the nearest bone; a thick bone (torso) reaches
## further than a thin one (forearm).
const BONE_REACH := {"head": 1.8, "torso": 1.7, "n_upper": 1.0, "n_fore": 1.0, "f_upper": 1.0, "f_fore": 1.0,
		"n_thigh": 1.3, "f_thigh": 1.3, "n_boot": 1.4, "f_boot": 1.4}

var src: Image
var joints := {}
## part -> {img: Image (part pixels only, source size), pivot, child, layer}
## ("big", the 4x copy of img, is added by big_image() on first use)
var parts := {}
## Accessories: name -> {layer, attach, hinge, move, amount} (see ix_cutout_model.gd).
var accessories := {}
## Parts cut by an exact pixel mask: no other pixel is given to them.
var _masked := {}


## `polys`: ordered [[part, [Vector2 or [x, y], ...], filter?], ...]; a pixel belongs to
## the first outline holding it (and passing its colour filter), else to the nearest
## body bone (an outline named "_bone" sends its pixels to the nearest bone too, ahead
## of later outlines: the body inside a wing fan). An outline can also be an exact
## pixel mask (see _in_mask). A Dictionary (part -> outline) is read in PARTS order.
func setup(source: Image, joint_table: Dictionary, polys, accessory_table := {}) -> void:
	src = source
	src.convert(Image.FORMAT_RGBA8)
	joints = {}
	for k in joint_table:
		var v = joint_table[k]
		if typeof(v) == TYPE_ARRAY and v.size() == 2:
			joints[k] = Vector2(v[0], v[1])
	accessories = accessory_table
	var order := []
	if typeof(polys) == TYPE_DICTIONARY:
		for def in PARTS:
			if polys.has(def[0]):
				order.append([def[0], polys[def[0]]])
	else:
		order = polys
	var outlines := []
	for entry in order:
		var filter: Dictionary = entry[2] if entry.size() > 2 else {}
		if typeof(entry[1]) == TYPE_DICTIONARY:
			outlines.append([entry[0], entry[1], filter])
			_masked[entry[0]] = true
			continue
		var pts := PackedVector2Array()
		for p in entry[1]:
			pts.append(p if typeof(p) == TYPE_VECTOR2 else Vector2(p[0], p[1]))
		outlines.append([entry[0], pts, filter])
	var w := src.get_width()
	var h := src.get_height()
	var imgs := {}
	var names := []
	for def in PARTS:
		names.append(def[0])
	for name in accessories:
		names.append(name)
	for name in names:
		var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
		img.fill(Color(0, 0, 0, 0))
		imgs[name] = img
	for y in h:
		for x in w:
			var c := src.get_pixel(x, y)
			if c.a <= 0.0:
				continue
			var q := Vector2(x + 0.5, y + 0.5)
			var owner := ""
			for o in outlines:
				var inside: bool = _in_mask(o[1], x, y) if typeof(o[1]) == TYPE_DICTIONARY \
						else Geometry2D.is_point_in_polygon(q, o[1])
				if inside and _passes(c, o[2]):
					owner = o[0]
					break
			if owner == "" or owner == "_bone":
				owner = _nearest_bone(q)
			if imgs.has(owner):
				imgs[owner].set_pixel(x, y, c)
	for name in imgs:
		_clean(imgs[name])
	for def in PARTS:
		var img: Image = imgs[def[0]]
		parts[def[0]] = {"img": img, "pivot": joints[def[1]], "child": joints[def[2]], "layer": def[3]}
	for name in accessories:
		var a: Dictionary = accessories[name]
		var hinge := Vector2(a.hinge[0], a.hinge[1])
		var img: Image = imgs[name]
		if a.has("fill"):
			_fill(img, a.fill, Color(a.get("fill_color", "000000")))
		parts[name] = {"img": img, "pivot": hinge, "child": hinge + Vector2(0, 10), "layer": a.layer}


## A figure drawn part by part (tools/sprites/figures/): `atlas` holds every part's
## full drawing side by side (one canvas each, in `names` order), so a part keeps the
## pixels the parts in front of it cover and no hole opens when they move.
func setup_parts(atlas: Image, names: Array, joint_table: Dictionary, accessory_table := {}) -> void:
	atlas.convert(Image.FORMAT_RGBA8)
	var w: int = atlas.get_width() / names.size()
	var h: int = atlas.get_height()
	src = Image.create(w, h, false, Image.FORMAT_RGBA8)
	src.fill(Color(0, 0, 0, 0))
	joints = {}
	for k in joint_table:
		var v = joint_table[k]
		if typeof(v) == TYPE_ARRAY and v.size() == 2:
			joints[k] = Vector2(v[0], v[1])
	accessories = accessory_table
	for i in names.size():
		var img := atlas.get_region(Rect2i(i * w, 0, w, h))
		src.blend_rect(img, Rect2i(0, 0, w, h), Vector2i.ZERO)
		var name: String = names[i]
		for def in PARTS:
			if def[0] == name:
				parts[name] = {"img": img, "pivot": joints[def[1]], "child": joints[def[2]], "layer": def[3]}
		if accessories.has(name):
			var a: Dictionary = accessories[name]
			var hinge := Vector2(a.hinge[0], a.hinge[1])
			parts[name] = {"img": img, "pivot": hinge, "child": hinge + Vector2(0, 10), "layer": a.layer}
	for def in PARTS:
		if not parts.has(def[0]):
			var empty := Image.create(w, h, false, Image.FORMAT_RGBA8)
			empty.fill(Color(0, 0, 0, 0))
			parts[def[0]] = {"img": empty, "pivot": joints[def[1]], "child": joints[def[2]], "layer": def[3]}


## An outline given as an exact pixel mask: {"at": [x, y], "rows": ["..##.", ...]}
## ("#" = inside), used for the head, which is drawn on its own and pasted on the body.
static func _in_mask(m: Dictionary, x: int, y: int) -> bool:
	var ry: int = y - int(m.at[1])
	var rx: int = x - int(m.at[0])
	if ry < 0 or rx < 0 or ry >= m.rows.size():
		return false
	var row: String = m.rows[ry]
	return rx < row.length() and row[rx] == "#"


## Drops outline pixels left over from a neighbouring part (dark pixels touching none
## of this part's colour) and specks of 1-2 pixels, which would otherwise trail behind
## a moving part.
static func _clean(img: Image) -> void:
	var w := img.get_width()
	var h := img.get_height()
	var src: Image = img.duplicate()
	for y in h:
		for x in w:
			var c := src.get_pixel(x, y)
			if c.a <= 0.0 or c.v > 0.16:
				continue
			var keep := false
			for o in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var q: Vector2i = Vector2i(x, y) + o
				if q.x >= 0 and q.y >= 0 and q.x < w and q.y < h:
					var n := src.get_pixelv(q)
					if n.a > 0.0 and n.v > 0.16:
						keep = true
						break
			if not keep:
				img.set_pixel(x, y, Color(0, 0, 0, 0))
	var seen := PackedByteArray()
	seen.resize(w * h)
	seen.fill(0)
	for y in h:
		for x in w:
			if seen[y * w + x] == 1 or img.get_pixel(x, y).a <= 0.0:
				continue
			var comp: Array[Vector2i] = []
			var stack: Array[Vector2i] = [Vector2i(x, y)]
			seen[y * w + x] = 1
			while not stack.is_empty():
				var p: Vector2i = stack.pop_back()
				comp.append(p)
				for dy in [-1, 0, 1]:
					for dx in [-1, 0, 1]:
						var q := p + Vector2i(dx, dy)
						if q.x < 0 or q.y < 0 or q.x >= w or q.y >= h or seen[q.y * w + q.x] == 1:
							continue
						if img.get_pixelv(q).a > 0.0:
							seen[q.y * w + q.x] = 1
							stack.append(q)
			if comp.size() <= 2:
				for p in comp:
					img.set_pixelv(p, Color(0, 0, 0, 0))


## The hidden part of an accessory (a cape's top behind the body): empty pixels inside
## the `fill` outline take `col`, so the piece stays whole when it swings out.
static func _fill(img: Image, poly: Array, col: Color) -> void:
	var pts := PackedVector2Array()
	for p in poly:
		pts.append(Vector2(p[0], p[1]))
	for y in img.get_height():
		for x in img.get_width():
			if img.get_pixel(x, y).a <= 0.0 and Geometry2D.is_point_in_polygon(Vector2(x + 0.5, y + 0.5), pts):
				img.set_pixel(x, y, col)


## Colour filter of an outline: {"hue": [lo, hi], "sat": min} keeps the pixels of that
## hue range (a purple cape behind a blue body), {"dark": v} also keeps outline-dark ones.
static func _passes(c: Color, f: Dictionary) -> bool:
	if f.is_empty():
		return true
	if f.has("dark") and c.v <= float(f.dark):
		return true
	if f.has("hue"):
		var h: Array = f.hue
		var in_hue := c.h >= float(h[0]) and c.h <= float(h[1]) if float(h[0]) <= float(h[1]) else (c.h >= float(h[0]) or c.h <= float(h[1]))
		return in_hue and c.s >= float(f.get("sat", 0.0)) and c.v >= float(f.get("val", 0.0))
	return false


func _nearest_bone(q: Vector2) -> String:
	var best := "torso"
	var bd := INF
	for def in PARTS:
		if _masked.has(def[0]):
			continue
		var a: Vector2 = joints[def[1]]
		var b: Vector2 = joints[def[2]]
		if def[0] == "head":
			b = a + (b - a) * 2.0
		var d: float = q.distance_to(Geometry2D.get_closest_point_to_segment(q, a, b)) / float(BONE_REACH[def[0]])
		if d < bd:
			bd = d
			best = def[0]
	return best


## Pixels of the drawing not claimed by any part (to check the cut).
func leftovers() -> int:
	var n := 0
	for y in src.get_height():
		for x in src.get_width():
			if src.get_pixel(x, y).a <= 0.0:
				continue
			var hit := false
			for name in parts:
				if parts[name].img.get_pixel(x, y).a > 0.0:
					hit = true
					break
			if not hit:
				n += 1
	return n


## The 4x Scale2x copy of a part for RotSprite sampling, built on first use (only the
## old frame-sheet bake rotates on the CPU).
func big_image(part: String) -> Image:
	var p: Dictionary = parts[part]
	if not p.has("big"):
		p["big"] = scale2x(scale2x(p.img))
	return p.big


## Rotation that turns `part` from its rest direction (pivot -> child in the drawing)
## to `dir`; 0 when either is too short to have a direction.
func part_rotation(part: String, dir: Vector2) -> float:
	var p: Dictionary = parts[part]
	var rest: Vector2 = p.child - p.pivot
	if dir.length() > 0.001 and rest.length() > 0.001:
		return wrapf(dir.angle() - rest.angle(), -PI, PI)
	return 0.0


## Old frame-sheet bake: draws `part` into `dst` so its pivot joint lands on `at` and
## its pivot -> child direction points along `dir` (cell pixels).
## `scale` enlarges the part about its pivot (an accessory drawn bigger than the
## drawing, e.g. wings); a scaled part always takes the RotSprite path.
func draw_part(dst: Image, part: String, at: Vector2, dir: Vector2, scale := 1.0) -> void:
	var p: Dictionary = parts[part]
	var delta := part_rotation(part, dir)
	var img: Image = p.img
	var pivot: Vector2 = p.pivot
	var unscaled := absf(scale - 1.0) < 0.001
	if absf(delta) < 0.035 and unscaled:
		# Unrotated: copy pixel for pixel (rounded placement).
		var off := (at - pivot).round()
		for y in img.get_height():
			for x in img.get_width():
				var c := img.get_pixel(x, y)
				if c.a > 0.0:
					_put(dst, int(x + off.x), int(y + off.y), c)
		return
	var big := big_image(part)
	var cs := cos(-delta)
	var sn := sin(-delta)
	# Destination bounding box: the source box rotated about the pivot.
	var box := Rect2(at, Vector2.ZERO)
	for corner in [Vector2.ZERO, Vector2(img.get_width(), 0), Vector2(0, img.get_height()), Vector2(img.get_size())]:
		box = box.expand(at + (corner - pivot).rotated(delta) * scale)
	var x0 := int(floor(box.position.x)) - 1
	var y0 := int(floor(box.position.y)) - 1
	var x1 := int(ceil(box.end.x)) + 1
	var y1 := int(ceil(box.end.y)) + 1
	for y in range(y0, y1):
		for x in range(x0, x1):
			var d := (Vector2(x + 0.5, y + 0.5) - at) / scale
			var s := Vector2(d.x * cs - d.y * sn, d.x * sn + d.y * cs) + pivot
			var bx := int(floor(s.x * 4.0))
			var by := int(floor(s.y * 4.0))
			if bx < 0 or by < 0 or bx >= big.get_width() or by >= big.get_height():
				continue
			var c := big.get_pixel(bx, by)
			if c.a > 0.0:
				_put(dst, x, y, c)


static func _put(dst: Image, x: int, y: int, c: Color) -> void:
	if x >= 0 and y >= 0 and x < dst.get_width() and y < dst.get_height():
		dst.set_pixel(x, y, c)


## Scale2x (EPX): doubles an image, rounding diagonal steps.
static func scale2x(img: Image) -> Image:
	var w := img.get_width()
	var h := img.get_height()
	var out := Image.create(w * 2, h * 2, false, Image.FORMAT_RGBA8)
	for y in h:
		for x in w:
			var p := img.get_pixel(x, y)
			var a := img.get_pixel(x, y - 1) if y > 0 else p
			var b := img.get_pixel(x + 1, y) if x < w - 1 else p
			var c := img.get_pixel(x - 1, y) if x > 0 else p
			var d := img.get_pixel(x, y + 1) if y < h - 1 else p
			out.set_pixel(x * 2, y * 2, a if (c == a and c != d and a != b) else p)
			out.set_pixel(x * 2 + 1, y * 2, b if (a == b and a != c and b != d) else p)
			out.set_pixel(x * 2, y * 2 + 1, c if (d == c and d != b and c != a) else p)
			out.set_pixel(x * 2 + 1, y * 2 + 1, d if (b == d and b != a and d != c) else p)
	return out
