extends "res://tools/sprites/cutout_model.gd"
## SABLE: the part-by-part standing drawing from tools/sprites/figures/sable_figure.gd,
## cut into parts and posed like IX. The pauldrons are parts of their own on the torso,
## so they stay on the shoulders while the sword arm swings. The sword arm is the near
## arm turned about the shoulder plus a blade part drawn once, pointing right
## (arm_rig / extra_parts); the game turns it continuously.

## Pose space of rig.gd / anims.gd per world unit (the art density comes from the
## drawing's JSON).
const RIG_SCALE := 2.0
const RIG := {"thigh": 6.0, "shin": 11.6, "torso": 9.0, "pelvis_y": -23.0, "near_sx": -6.0, "far_sx": 3.0,
		"shoulder_drop": 2.0, "near_hx": -2.5, "far_hx": 2.0, "stance": 2.0}

const LAYERS := ["back", "far_arm", "far_leg", "body", "near_leg", "head", "near_arm"]
const VARIANTS := ["default"]
const LAYER_SLOT := {"back": "body", "far_arm": "arm", "far_leg": "leg", "body": "body",
		"near_leg": "leg", "head": "head", "near_arm": "arm"}
const OUTLINE := Color("0b0f20")

## Sword arm: the upper arm leads the blade by this angle, the forearm lies along it.
const ARM_LEAD := 0.2
## World units: the fist sits this far past the hand joint; the blade runs from the
## fist for BLADE_LEN_UNITS and ends in a point BLADE_TIP_UNITS long. The point lands
## about 44 units from the shoulder, the radius of the slash crescents
## (sprite_visual.gd SLASH) and of the hitboxes in saber_attack.gd.
const GRIP_UNITS := 1.25
const BLADE_LEN_UNITS := 30.0
const BLADE_TIP_UNITS := 2.5
const BLADE := [Color("0c3a48"), Color("1d8fa0"), Color("5fe7f0"), Color("c9fbff"), Color("ffffff")]
const GUARD := [Color("4a1e08"), Color("a8501c"), Color("f08a3a"), Color("ffc28a"), Color("fff0dc")]
## Blade canvas in pose-space texels and the fist inside it (room for the guard and
## the outline round it).
const BLADE_CANVAS := Vector2i(78, 17)
const BLADE_FIST := Vector2(8, 8)
## Old saber sheet: angles, cell and shoulder origin in world units.
const ANGLES := 16
const SABER_CELL_UNITS := Vector2(98, 98)
const SABER_ORIGIN_UNITS := Vector2(49, 49)


func _art_name(_v: String) -> String:
	return "sable"


func weapon() -> String:
	return "saber"


## Sword arm joints for a blade along `angle` (0 = forward, + = clockwise / downwards)
## with the shoulder at `origin`, in the drawing's texels: elbow, hand, fist and the
## blade's point.
func _saber(v: String, origin: Vector2, angle: float) -> Dictionary:
	var j: Dictionary = _cutout(v).joints
	var k := density(v)
	var dir := Vector2.RIGHT.rotated(angle)
	var upper: float = (j.n_elbow as Vector2).distance_to(j.n_shoulder)
	var fore: float = (j.n_hand as Vector2).distance_to(j.n_elbow)
	var el: Vector2 = origin + dir.rotated(ARM_LEAD) * upper
	var ha: Vector2 = el + dir * fore
	var fist: Vector2 = ha + dir * GRIP_UNITS * k
	return {"el": el, "ha": ha, "fist": fist, "tip": fist + dir * (BLADE_LEN_UNITS + BLADE_TIP_UNITS) * k}


func weapon_tip(v: String) -> Vector2:
	return _saber(v, Vector2.ZERO, 0.0).tip


func arm_rig(v: String) -> Dictionary:
	var c = _cutout(v)
	var s := _saber(v, Vector2.ZERO, 0.0)
	# Blade behind the fist, then the arm; the pauldron stays on the torso.
	return {"parts": [
		{"name": "blade", "at": s.fist, "rot": 0.0},
		{"name": "n_upper", "at": Vector2.ZERO, "rot": c.part_rotation("n_upper", s.el)},
		{"name": "n_fore", "at": s.el, "rot": c.part_rotation("n_fore", s.ha - s.el)},
	], "keep": ["n_pad"]}


## The blade and its guard, drawn once pointing right at the drawing's density.
func extra_parts(v: String) -> Array:
	var k := density(v)
	var img := render_scaled(func(r: Raster, shift: Vector2) -> void:
		_paint_blade(r, BLADE_FIST + shift, Vector2.RIGHT), BLADE_CANVAS, k)
	return [{"name": "blade", "img": img, "pivot": BLADE_FIST * k / pose_scale()}]


## A long saber (about 0.6 of SABLE's height) and its guard with the fist at `fist`,
## pointing along `dir`, in pose-space texels (the scale raster.gd's 1 texel lines
## are made for; render_scaled() takes it to other densities).
func _paint_blade(r: Raster, fist: Vector2, dir: Vector2) -> void:
	var s := pose_scale()
	var nrm := Vector2(-dir.y, dir.x)
	r.selout = true
	var b0: Vector2 = fist + dir * 3.0
	var b1: Vector2 = fist + dir * BLADE_LEN_UNITS * s
	r.poly(PackedVector2Array([b0 + nrm * 2.8, b1 + nrm * 1.6, b1 + dir * BLADE_TIP_UNITS * s, b1 - nrm * 1.6,
			b0 - nrm * 2.8]), BLADE, {"shade": 2.0})
	r.poly(PackedVector2Array([b0 + nrm * 0.8, b1 + dir * 2.0, b0 - nrm * 0.4]), [BLADE[3], BLADE[4], BLADE[4],
			BLADE[4], BLADE[4]], {"line": false, "flat": true})
	r.limb(fist + dir * 2.4 - nrm * 4.6, fist + dir * 2.4 + nrm * 4.6, 3.0, 3.0, GUARD)
	r.finish(OUTLINE)


# --- old frame-sheet bake (comparisons only) ----------------------------------------------

## Sword arm sheet: shoulder at the origin, arm + saber pointing along each angle.
func extras() -> Array:
	var angles := []
	for i in ANGLES:
		angles.append(snappedf(TAU * i / ANGLES, 0.0001))
	return [{"name": "saber", "cell": Vector2i(SABER_CELL_UNITS * pose_scale()),
			"origin": SABER_ORIGIN_UNITS * pose_scale(), "angles": angles}]


func draw_extra(r: Raster, name: String, origin: Vector2, v: String, angle: float) -> void:
	if name != "saber" or not can_bake(v):
		return
	var c = _cutout(v)
	var j: Dictionary = c.joints
	var s := _saber(v, origin, angle)
	# Blade behind the fist (own raster so its outline stays off the arm), then guard.
	var br := Raster.new(r.w, r.h)
	_paint_blade(br, s.fist, Vector2.RIGHT.rotated(angle))
	r.img.blend_rect(br.img, Rect2i(0, 0, r.w, r.h), Vector2i.ZERO)
	c.draw_part(r.img, "n_upper", origin, s.el - origin)
	c.draw_part(r.img, "n_fore", s.el, s.ha - s.el)
	# The pauldron stays on the shoulder as drawn.
	var pad: Dictionary = c.parts.n_pad
	var pp: Vector2 = pad.pivot
	var pc: Vector2 = pad.child
	c.draw_part(r.img, "n_pad", origin + (pp - (j.n_shoulder as Vector2)), pc - pp)
