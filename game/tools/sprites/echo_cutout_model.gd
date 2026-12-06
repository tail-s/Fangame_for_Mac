extends "res://tools/sprites/cutout_model.gd"
## ECHO: the part-by-part standing drawing from tools/sprites/figures/echo_figure.gd,
## cut into parts and posed like IX. The aiming arm is the near arm turned about the
## shoulder to the aim (arm_rig; the pistol is painted into the forearm part, its
## barrel end is weapon_tip); the small crawler form of the copy ability stays the
## 1x drawing from echo_model.gd, doubled with Scale2x, as a two-frame strip.

const EchoModel = preload("res://tools/sprites/echo_model.gd")

## Pose space of rig.gd / anims.gd per world unit (the art density comes from the
## drawing's JSON).
const RIG_SCALE := 2.0
const RIG := {"thigh": 6.0, "shin": 11.6, "torso": 9.0, "pelvis_y": -23.0, "near_sx": -6.0, "far_sx": 3.0,
		"shoulder_drop": 2.0, "near_hx": -2.5, "far_hx": 2.0, "stance": 2.0}

const LAYERS := ["back", "far_arm", "far_leg", "body", "near_leg", "head", "near_arm"]
const VARIANTS := ["default"]
const LAYER_SLOT := {"back": "body", "far_arm": "arm", "far_leg": "leg", "body": "body",
		"near_leg": "leg", "head": "head", "near_arm": "arm"}
const OUTLINE := Color("0c1426")

## Pistol arm: the upper arm drops this far (radians) below the aim, the forearm and
## pistol lie along it.
const ARM_DROP := 0.45
## Barrel end past the hand joint in world units (the pistol drawn in echo_figure.gd
## reaches 7 units from the fist).
const BARREL_UNITS := 7.5
## Crawler strip: texels per world unit (1x art doubled), cell and feet origin in
## world units, step frames.
const MINI_DENSITY := 2.0
const MINI_CELL_UNITS := Vector2(20, 16)
const MINI_ORIGIN_UNITS := Vector2(10, 15)
const MINI_FRAMES := 2
## Old pistol sheet: angles, cell and shoulder origin in world units.
const ANGLES := 16
const PISTOL_CELL_UNITS := Vector2(44, 44)
const PISTOL_ORIGIN_UNITS := Vector2(22, 22)


func _art_name(_v: String) -> String:
	return "echo"


func weapon() -> String:
	return "pistol"


## Upper arm dropped a little below the aim, forearm and pistol along it: elbow, hand
## and barrel end for the shoulder at `origin`, in the drawing's texels.
func _pistol_layout(origin: Vector2, angle: float, v := "default") -> Dictionary:
	var c = _cutout(v)
	var j: Dictionary = c.joints
	var dir := Vector2.RIGHT.rotated(angle)
	var upper: float = (j.n_elbow as Vector2).distance_to(j.n_shoulder)
	var fore: float = (j.n_hand as Vector2).distance_to(j.n_elbow)
	var el: Vector2 = origin + dir.rotated(ARM_DROP) * upper
	var ha: Vector2 = el + dir * fore
	return {"el": el, "ha": ha, "tip": ha + dir * BARREL_UNITS * density(v)}


func weapon_tip(v: String) -> Vector2:
	return _pistol_layout(Vector2.ZERO, 0.0, v).tip


func arm_rig(v: String) -> Dictionary:
	var c = _cutout(v)
	var lay := _pistol_layout(Vector2.ZERO, 0.0, v)
	# The shoulder guard stays on the torso.
	return {"parts": [
		{"name": "n_upper", "at": Vector2.ZERO, "rot": c.part_rotation("n_upper", lay.el)},
		{"name": "n_fore", "at": lay.el, "rot": c.part_rotation("n_fore", lay.ha - lay.el)},
	], "keep": ["n_pad"]}


## The crawler's step frames side by side.
func strips() -> Array:
	var cell := Vector2i(MINI_CELL_UNITS * MINI_DENSITY)
	var origin := MINI_ORIGIN_UNITS * MINI_DENSITY
	var img := Image.create(cell.x * MINI_FRAMES, cell.y, false, Image.FORMAT_RGBA8)
	for step in MINI_FRAMES:
		var frame := _mini_image(cell, origin, step)
		img.blit_rect(frame, Rect2i(Vector2i.ZERO, cell), Vector2i(step * cell.x, 0))
	return [{"name": "mini", "img": img, "cell": cell, "origin": origin, "frames": MINI_FRAMES,
			"density": MINI_DENSITY}]


## One crawler frame: echo_model.gd's 1x drawing doubled with Scale2x.
func _mini_image(cell: Vector2i, origin: Vector2, step: int) -> Image:
	var small := Raster.new(cell.x / 2, cell.y / 2)
	var old = EchoModel.new()
	old.draw_extra(small, "mini", origin / 2.0, "default", float(step))
	small.finish(EchoModel.OUTLINE)
	return Cutout.scale2x(small.img)


# --- old frame-sheet bake (comparisons only) ----------------------------------------------

func extras() -> Array:
	var s := pose_scale()
	var angles := []
	for i in ANGLES:
		angles.append(snappedf(TAU * i / ANGLES, 0.0001))
	var t: Vector2 = weapon_tip("default") * (s / density("default"))
	return [
		{"name": "pistol", "cell": Vector2i(PISTOL_CELL_UNITS * s), "origin": PISTOL_ORIGIN_UNITS * s,
				"angles": angles, "tip": [snappedf(t.x, 0.5), snappedf(t.y, 0.5)]},
		{"name": "mini", "cell": Vector2i(MINI_CELL_UNITS * MINI_DENSITY), "origin": MINI_ORIGIN_UNITS * MINI_DENSITY,
				"angles": [0.0, 1.0]},
	]


func draw_extra(r: Raster, name: String, origin: Vector2, v: String, angle: float) -> void:
	if name == "mini":
		var big := _mini_image(Vector2i(r.w, r.h), origin, int(angle))
		r.img.blend_rect(big, Rect2i(Vector2i.ZERO, big.get_size()), Vector2i.ZERO)
		return
	if name != "pistol" or not can_bake(v):
		return
	var c = _cutout(v)
	var j: Dictionary = c.joints
	var lay := _pistol_layout(origin, angle, v)
	c.draw_part(r.img, "n_upper", origin, lay.el - origin)
	c.draw_part(r.img, "n_fore", lay.el, lay.ha - lay.el)
	# The shoulder guard stays on as drawn.
	var pad: Dictionary = c.parts.n_pad
	var pp: Vector2 = pad.pivot
	var pc: Vector2 = pad.child
	c.draw_part(r.img, "n_pad", origin + (pp - (j.n_shoulder as Vector2)), pc - pp)
