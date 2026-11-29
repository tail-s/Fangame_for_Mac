extends RefCounted
## Cutout sprite rig (phase 15): a finished standing drawing of a character (a body
## sheet, `art/<name>.png`, with the joint positions in `art/<name>_joints.json`) is
## cut into parts by polygons and re-posed for every animation frame by rotating each
## part around its joint, so every frame keeps the drawing's own pixels.
##
## Rotation is RotSprite-style: the part is enlarged 4x with Scale2x twice (which
## rounds diagonal edges instead of blowing pixels up into blocks), then every
## destination pixel samples it. An unrotated part is copied pixel for pixel, so the
## rest pose reproduces the drawing exactly.
##
## Joint names follow rig.gd: pelvis, neck, head, {n,f}_shoulder / _elbow / _hand /
## _hip / _knee / _ankle ("n" = near the viewer).

## part name -> {poly: PackedVector2Array (source px), pivot: joint, child: joint, layer}
## The order is the cutting priority: a pixel belongs to the first polygon holding it.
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
## Draw order of the parts inside each layer (back to front).
const LAYER_PARTS := {
	"far_arm": ["f_fore", "f_upper"],
	"far_leg": ["f_thigh", "f_boot"],
	"body": ["torso"],
	"near_leg": ["n_thigh", "n_boot"],
	"head": ["head"],
	"near_arm": ["n_fore", "n_upper"],
}

var src: Image
var joints := {}
## part -> {img: Image (part pixels only, source size), big: Image (x4), pivot, child}
var parts := {}


## `polys`: part name -> Array of Vector2 (source pixel coordinates).
func setup(source: Image, joint_table: Dictionary, polys: Dictionary) -> void:
	src = source
	src.convert(Image.FORMAT_RGBA8)
	joints = {}
	for k in joint_table:
		var v = joint_table[k]
		if typeof(v) == TYPE_ARRAY and v.size() == 2:
			joints[k] = Vector2(v[0], v[1])
	var taken := PackedByteArray()
	taken.resize(src.get_width() * src.get_height())
	taken.fill(0)
	for def in PARTS:
		var name: String = def[0]
		var poly := PackedVector2Array(polys.get(name, []))
		var img := Image.create(src.get_width(), src.get_height(), false, Image.FORMAT_RGBA8)
		img.fill(Color(0, 0, 0, 0))
		if poly.size() >= 3:
			for y in src.get_height():
				for x in src.get_width():
					var i := y * src.get_width() + x
					if taken[i] == 1:
						continue
					var c := src.get_pixel(x, y)
					if c.a <= 0.0:
						continue
					if Geometry2D.is_point_in_polygon(Vector2(x + 0.5, y + 0.5), poly):
						img.set_pixel(x, y, c)
						taken[i] = 1
		parts[name] = {"img": img, "big": scale2x(scale2x(img)), "pivot": joints[def[1]], "child": joints[def[2]],
				"layer": def[3]}


## Pixels of the drawing not claimed by any part polygon (to check the cut).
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


## Draws `part` into `dst` so its pivot joint lands on `at` and its pivot -> child
## direction points along `dir` (cell pixels).
func draw_part(dst: Image, part: String, at: Vector2, dir: Vector2) -> void:
	var p: Dictionary = parts[part]
	var rest: Vector2 = p.child - p.pivot
	var delta := 0.0
	if dir.length() > 0.001 and rest.length() > 0.001:
		delta = wrapf(dir.angle() - rest.angle(), -PI, PI)
	var img: Image = p.img
	var pivot: Vector2 = p.pivot
	if absf(delta) < 0.035:
		# Unrotated: copy pixel for pixel (rounded placement).
		var off := (at - pivot).round()
		for y in img.get_height():
			for x in img.get_width():
				var c := img.get_pixel(x, y)
				if c.a > 0.0:
					_put(dst, int(x + off.x), int(y + off.y), c)
		return
	var big: Image = p.big
	var cs := cos(-delta)
	var sn := sin(-delta)
	# Destination bounding box: the source box rotated about the pivot.
	var box := Rect2(at, Vector2.ZERO)
	for corner in [Vector2.ZERO, Vector2(img.get_width(), 0), Vector2(0, img.get_height()), Vector2(img.get_size())]:
		box = box.expand(at + (corner - pivot).rotated(delta))
	var x0 := int(floor(box.position.x)) - 1
	var y0 := int(floor(box.position.y)) - 1
	var x1 := int(ceil(box.end.x)) + 1
	var y1 := int(ceil(box.end.y)) + 1
	for y in range(y0, y1):
		for x in range(x0, x1):
			var d := Vector2(x + 0.5, y + 0.5) - at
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
