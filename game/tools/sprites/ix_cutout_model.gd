extends RefCounted
## IX at 2x resolution (phase 15): the armor drawings in tools/sprites/art/ (a finished
## standing pose per armor, matched to the design sheet; IX's own head) re-posed for
## every animation frame by the cutout rig (cutout.gd).
##   art/ix_<armor>.png      standing drawing (66x98 source pixels, ground at y 97)
##   art/ix_joints.json       joint positions in that drawing
## Armors without their own drawing yet are recoloured from the basic armor (blue
## plates -> the armor's colour, cyan lights -> its energy colour).

const Raster = preload("res://tools/sprites/raster.gd")
const Cutout = preload("res://tools/sprites/cutout.gd")
const ArmorData = preload("res://scripts/armor/armor_data.gd")

const ART := "res://tools/sprites/art/"
## Cell in texels (2 texels per world pixel); origin = between the feet on the ground.
const CELL := Vector2i(128, 112)
const ORIGIN := Vector2(64, 104)
## Texels per world pixel (sprite_visual draws the sheet at 1 / RES).
const RES := 2
const RIG_SCALE := 2.0
## Proportions measured on the drawing (rig units = world pixels).
const RIG := {"thigh": 6.0, "shin": 11.6, "torso": 9.0, "pelvis_y": -23.0, "near_sx": -6.0, "far_sx": 3.0,
		"shoulder_drop": 2.0, "near_hx": -2.5, "far_hx": 2.0, "stance": 2.0}
## The standing frames use the drawing's own pose (angles measured on it).
const POSE_OVERRIDE := {
	"idle": {"nh": -0.5, "nk": -0.245, "fh": 0.266, "fk": 0.311, "ns": -0.46, "ne": 0.3, "fs": 0.46, "fe": -0.22,
			"lean": 0.0, "head": 0.0},
}

const LAYERS := ["wings", "far_arm", "far_leg", "body", "near_leg", "head", "near_arm"]
const VARIANTS := ArmorData.ARMORS
const LAYER_SLOT := {"wings": "body", "far_arm": "arm", "far_leg": "leg", "body": "body",
		"near_leg": "leg", "head": "head", "near_arm": "arm"}
const OUTLINE := Color("070a1a")

## Part polygons on the drawing (source pixels); see cutout.gd PARTS for the order.
const POLYS := {
	"head": [Vector2(10, 0), Vector2(60, 0), Vector2(60, 31), Vector2(40, 31), Vector2(40, 34), Vector2(28, 34),
			Vector2(28, 31), Vector2(10, 31)],
	"n_upper": [Vector2(12, 30), Vector2(30, 30), Vector2(29, 41), Vector2(24, 45), Vector2(15, 45), Vector2(12, 40)],
	"n_fore": [Vector2(8, 42), Vector2(25, 42), Vector2(25, 62), Vector2(8, 62)],
	"f_upper": [Vector2(38, 30), Vector2(54, 30), Vector2(54, 41), Vector2(49, 45), Vector2(41, 45), Vector2(38, 41)],
	"f_fore": [Vector2(41, 42), Vector2(58, 42), Vector2(58, 62), Vector2(41, 62)],
	"torso": [Vector2(24, 30), Vector2(42, 30), Vector2(42, 56), Vector2(24, 56)],
	"n_thigh": [Vector2(22, 50), Vector2(35, 50), Vector2(35, 63), Vector2(20, 63)],
	"f_thigh": [Vector2(35, 50), Vector2(46, 50), Vector2(46, 63), Vector2(35, 63)],
	"n_boot": [Vector2(0, 58), Vector2(33, 58), Vector2(33, 98), Vector2(0, 98)],
	"f_boot": [Vector2(33, 58), Vector2(66, 58), Vector2(66, 98), Vector2(33, 98)],
}
## Hue of the armor plates (blue in the basic drawing) and of the energy lights per armor.
const PLATE_HUE := {"brave": 0.76, "boost": 0.31, "defense": 0.07, "ranger": 0.53, "ultimate": 0.8}
const LIGHT_HUE := {"brave": 0.8, "boost": 0.28, "defense": 0.11, "ranger": 0.5, "ultimate": 0.13}
## Source -> cell offset of the rest pose (source pelvis x 35 over the origin, ground 97 -> 104).
const SRC_TO_CELL := Vector2(29, 7)

var _cut := {}  # variant -> Cutout
var _joints := {}


func has_layer(layer: String, _variant: String) -> bool:
	return layer != "wings"


func _cutout(v: String):
	if _cut.has(v):
		return _cut[v]
	if _joints.is_empty():
		_joints = JSON.parse_string(FileAccess.get_file_as_string(ART + "ix_joints.json"))
	var path := ART + "ix_%s.png" % v
	var img: Image
	if FileAccess.file_exists(path):
		img = Image.load_from_file(ProjectSettings.globalize_path(path))
	else:
		img = _recolor(Image.load_from_file(ProjectSettings.globalize_path(ART + "ix_neutral.png")), v)
	var c := Cutout.new()
	var polys := {}
	for k in POLYS:
		polys[k] = POLYS[k]
	c.setup(img, _joints, polys)
	_cut[v] = c
	return c


## Placeholder look for an armor without its own drawing: blue plates take the armor's
## hue, cyan lights its energy hue (whites, blacks, skin stay).
static func _recolor(img: Image, armor: String) -> Image:
	img.convert(Image.FORMAT_RGBA8)
	if not PLATE_HUE.has(armor):
		return img
	for y in img.get_height():
		for x in img.get_width():
			var c := img.get_pixel(x, y)
			if c.a <= 0.0 or c.s < 0.25:
				continue
			if c.h > 0.57 and c.h < 0.72:
				c.h = PLATE_HUE[armor]
				img.set_pixel(x, y, c)
			elif c.h > 0.46 and c.h <= 0.57:
				c.h = LIGHT_HUE[armor]
				img.set_pixel(x, y, c)
	return img


func draw(r: Raster, j: Dictionary, layer: String, variant: String) -> void:
	if not Cutout.LAYER_PARTS.has(layer):
		return
	var c = _cutout(variant)
	for part in Cutout.LAYER_PARTS[layer]:
		var p: Dictionary = c.parts[part]
		var pivot_name: String = _joint_name_of(part, 0)
		var child_name: String = _joint_name_of(part, 1)
		var at: Vector2 = j[pivot_name]
		var dir: Vector2 = j[child_name] - j[pivot_name]
		if part == "head":
			at = j.neck
			dir = j.head - j.neck
		c.draw_part(r.img, part, at, dir)


static func _joint_name_of(part: String, k: int) -> String:
	for def in Cutout.PARTS:
		if def[0] == part:
			return def[1 + k]
	return "pelvis"


# --- weapon arm --------------------------------------------------------------------------

## Shoulder-relative muzzle (texels) of the buster arm.
const MUZZLE := Vector2(30.0, 4.0)


func extras() -> Array:
	return [{"name": "buster", "cell": Vector2i(64, 48), "origin": Vector2(16, 16), "tip": [MUZZLE.x, MUZZLE.y]}]


## Buster arm: the near arm held out forward (upper arm slightly down, forearm level),
## with a charge light at the fist.
func draw_extra(r: Raster, name: String, origin: Vector2, v: String, _angle: float) -> void:
	if name != "buster":
		return
	var c = _cutout(v)
	var up := Vector2(sin(1.25), cos(1.25))
	var elbow := origin + up * 9.0
	c.draw_part(r.img, "n_fore", elbow, Vector2(1, 0.05))
	c.draw_part(r.img, "n_upper", origin, up)
	var e: Array = ArmorFxColors.light(v)
	var tip := elbow + Vector2(14, 1)
	for k in 3:
		var rr := 3.0 - k
		for dy in range(-3, 4):
			for dx in range(-3, 4):
				if Vector2(dx, dy).length() <= rr:
					Cutout._put(r.img, int(tip.x + dx), int(tip.y + dy), e[k])


## Charge light colours per armor (dark rim, mid, core).
class ArmorFxColors:
	static func light(v: String) -> Array:
		var h: float = LIGHT_HUE.get(v, 0.52)
		return [Color.from_hsv(h, 0.8, 0.7), Color.from_hsv(h, 0.6, 1.0), Color(1, 1, 1)]
