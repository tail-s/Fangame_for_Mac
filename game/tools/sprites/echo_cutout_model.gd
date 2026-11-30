extends "res://tools/sprites/cutout_model.gd"
## ECHO at 2x (phase 15 remodel): the part-by-part standing drawing from
## tools/sprites/figures/echo_figure.gd, re-posed by the cutout rig like IX. The
## aiming arm + pistol is its own sprite (16 angles; "tip" = barrel end at angle 0,
## turned with the aim); the small crawler form of the copy ability stays the 1x
## drawing from echo_model.gd, doubled with Scale2x.

const EchoModel = preload("res://tools/sprites/echo_model.gd")

const CELL := Vector2i(144, 128)
const ORIGIN := Vector2(72, 120)
const RES := 2
const RIG_SCALE := 2.0
const RIG := {"thigh": 6.0, "shin": 11.6, "torso": 9.0, "pelvis_y": -23.0, "near_sx": -6.0, "far_sx": 3.0,
		"shoulder_drop": 2.0, "near_hx": -2.5, "far_hx": 2.0, "stance": 2.0}

const LAYERS := ["back", "far_arm", "far_leg", "body", "near_leg", "head", "near_arm"]
const VARIANTS := ["default"]
const LAYER_SLOT := {"back": "body", "far_arm": "arm", "far_leg": "leg", "body": "body",
		"near_leg": "leg", "head": "head", "near_arm": "arm"}
const OUTLINE := Color("0c1426")

const ANGLES := 16
const PISTOL_CELL := Vector2i(88, 88)
const PISTOL_ORIGIN := Vector2(44, 44)
## Barrel end past the hand (the pistol drawn in echo_figure.gd: 14 texels from the fist).
const BARREL := 15.0


func _art_name(_v: String) -> String:
	return "echo"


func extras() -> Array:
	var angles := []
	for i in ANGLES:
		angles.append(snappedf(TAU * i / ANGLES, 0.0001))
	var lay := _pistol_layout(PISTOL_ORIGIN, 0.0)
	var t: Vector2 = lay.tip - PISTOL_ORIGIN
	return [
		{"name": "pistol", "cell": PISTOL_CELL, "origin": PISTOL_ORIGIN, "angles": angles,
				"tip": [snappedf(t.x, 0.5), snappedf(t.y, 0.5)]},
		{"name": "mini", "cell": Vector2i(40, 32), "origin": Vector2(20, 30), "angles": [0.0, 1.0]},
	]


## Upper arm dropped a little below the aim, forearm and pistol along it.
func _pistol_layout(origin: Vector2, angle: float) -> Dictionary:
	var c = _cutout("default")
	var j: Dictionary = c.joints
	var dir := Vector2.RIGHT.rotated(angle)
	var upper: float = (j.n_elbow as Vector2).distance_to(j.n_shoulder)
	var fore: float = (j.n_hand as Vector2).distance_to(j.n_elbow)
	var el: Vector2 = origin + dir.rotated(0.45) * upper
	var ha: Vector2 = el + dir * fore
	return {"el": el, "ha": ha, "tip": ha + dir * BARREL}


func draw_extra(r: Raster, name: String, origin: Vector2, v: String, angle: float) -> void:
	if name == "mini":
		var small := Raster.new(r.w / 2, r.h / 2)
		var old = EchoModel.new()
		old.draw_extra(small, "mini", origin / 2.0, v, angle)
		small.finish(EchoModel.OUTLINE)
		var big: Image = Cutout.scale2x(small.img)
		r.img.blend_rect(big, Rect2i(Vector2i.ZERO, big.get_size()), Vector2i.ZERO)
		return
	if name != "pistol":
		return
	var c = _cutout(v)
	var j: Dictionary = c.joints
	var lay := _pistol_layout(origin, angle)
	c.draw_part(r.img, "n_upper", origin, lay.el - origin)
	c.draw_part(r.img, "n_fore", lay.el, lay.ha - lay.el)
	# The shoulder guard stays on as drawn.
	var pad: Dictionary = c.parts.n_pad
	var pp: Vector2 = pad.pivot
	var pc: Vector2 = pad.child
	c.draw_part(r.img, "n_pad", origin + (pp - (j.n_shoulder as Vector2)), pc - pp)
