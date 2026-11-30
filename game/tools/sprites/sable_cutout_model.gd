extends "res://tools/sprites/cutout_model.gd"
## SABLE at 2x (phase 15 remodel): the part-by-part standing drawing from
## tools/sprites/figures/sable_figure.gd, re-posed by the cutout rig like IX. The
## pauldrons are parts of their own on the torso, so they stay on the shoulders while
## the sword arm (its own sprite, 16 angles) swings.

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
const OUTLINE := Color("0b0f20")

const ANGLES := 16
## Blade length from the fist (texels); the tip lands about 44 px from the shoulder,
## the radius of the slash crescents (sprite_visual.gd SLASH).
const BLADE_LEN := 60.0
const BLADE := [Color("0c3a48"), Color("1d8fa0"), Color("5fe7f0"), Color("c9fbff"), Color("ffffff")]
const GUARD := [Color("4a1e08"), Color("a8501c"), Color("f08a3a"), Color("ffc28a"), Color("fff0dc")]


func _art_name(_v: String) -> String:
	return "sable"


## Sword arm: shoulder at the origin, arm + saber pointing along `angle`
## (0 = forward, + = clockwise / downwards).
func extras() -> Array:
	var angles := []
	for i in ANGLES:
		angles.append(snappedf(TAU * i / ANGLES, 0.0001))
	return [{"name": "saber", "cell": Vector2i(196, 196), "origin": Vector2(98, 98), "angles": angles}]


func draw_extra(r: Raster, name: String, origin: Vector2, v: String, angle: float) -> void:
	if name != "saber":
		return
	var c = _cutout(v)
	var j: Dictionary = c.joints
	var dir := Vector2.RIGHT.rotated(angle)
	var nrm := Vector2(-dir.y, dir.x)
	var upper: float = (j.n_elbow as Vector2).distance_to(j.n_shoulder)
	var fore: float = (j.n_hand as Vector2).distance_to(j.n_elbow)
	var el: Vector2 = origin + dir.rotated(0.2) * upper
	var ha: Vector2 = el + dir * fore
	# Blade behind the fist (own raster so its outline stays off the arm), then guard.
	var br := Raster.new(r.w, r.h)
	br.selout = true
	var fist: Vector2 = ha + dir * 2.5
	# A long saber (about 0.6 of SABLE's height), so the slash trails ride its tip.
	var b0: Vector2 = fist + dir * 3.0
	var b1: Vector2 = fist + dir * BLADE_LEN
	br.poly(PackedVector2Array([b0 + nrm * 2.8, b1 + nrm * 1.6, b1 + dir * 5.0, b1 - nrm * 1.6, b0 - nrm * 2.8]),
			BLADE, {"shade": 2.0})
	br.poly(PackedVector2Array([b0 + nrm * 0.8, b1 + dir * 2.0, b0 - nrm * 0.4]), [BLADE[3], BLADE[4], BLADE[4],
			BLADE[4], BLADE[4]], {"line": false, "flat": true})
	br.limb(fist + dir * 2.4 - nrm * 4.6, fist + dir * 2.4 + nrm * 4.6, 3.0, 3.0, GUARD)
	br.finish(OUTLINE)
	r.img.blend_rect(br.img, Rect2i(0, 0, r.w, r.h), Vector2i.ZERO)
	c.draw_part(r.img, "n_upper", origin, el - origin)
	c.draw_part(r.img, "n_fore", el, ha - el)
	# The pauldron stays on the shoulder as drawn.
	var pad: Dictionary = c.parts.n_pad
	var pp: Vector2 = pad.pivot
	var pc: Vector2 = pad.child
	c.draw_part(r.img, "n_pad", origin + (pp - (j.n_shoulder as Vector2)), pc - pp)
