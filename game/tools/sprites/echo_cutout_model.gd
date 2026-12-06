extends "res://tools/sprites/cutout_model.gd"
## ECHO: the part-by-part standing drawing from tools/sprites/figures/echo_figure.gd,
## cut into parts and posed like IX. The aiming arm is the near arm turned about the
## shoulder to the aim (arm_rig; the pistol is painted into the forearm part, its
## barrel end is weapon_tip); the small crawler form of the copy ability is the
## crawler of echo_model.gd drawn at the drawing's density as a two-frame strip.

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
## Crawler strip: cell and feet origin in world units, step frames. It is drawn at
## the drawing's density: at 2 texels per unit it is the old 1x drawing doubled with
## Scale2x (pixel for pixel what the frame sheets had), at any other density the same
## shapes in pose space (0.5-unit outline, like the saber) resampled to the density.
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


## The crawler's step frames side by side, at the drawing's density.
func strips() -> Array:
	var k := density("default")
	var cell := Vector2i((MINI_CELL_UNITS * k).ceil())
	var origin := MINI_ORIGIN_UNITS * k
	var img := Image.create(cell.x * MINI_FRAMES, cell.y, false, Image.FORMAT_RGBA8)
	for step in MINI_FRAMES:
		var frame: Image
		if is_equal_approx(k, pose_scale()):
			frame = _mini_image(cell, origin, step)
		else:
			var pose_cell := Vector2i(MINI_CELL_UNITS * pose_scale())
			var pose_origin := MINI_ORIGIN_UNITS * pose_scale()
			frame = render_scaled(func(r: Raster, shift: Vector2) -> void:
				_paint_mini(r, pose_origin + shift, pose_scale(), step), pose_cell, k)
		img.blit_rect(frame, Rect2i(Vector2i.ZERO, cell), Vector2i(step * cell.x, 0))
	return [{"name": "mini", "img": img, "cell": cell, "origin": origin, "frames": MINI_FRAMES, "density": k}]


## One crawler frame at 2 texels per unit: echo_model.gd's 1x drawing doubled with
## Scale2x, as the old frame sheets had it.
func _mini_image(cell: Vector2i, origin: Vector2, step: int) -> Image:
	var small := Raster.new(cell.x / 2, cell.y / 2)
	var old = EchoModel.new()
	old.draw_extra(small, "mini", origin / 2.0, "default", float(step))
	small.finish(EchoModel.OUTLINE)
	return Cutout.scale2x(small.img)


## The crawler of echo_model.gd (round shell, gold eye, antenna, four legs) with the
## feet at `origin` and `u` texels per world unit, finished with its outline.
func _paint_mini(r: Raster, origin: Vector2, u: float, step: int) -> void:
	r.selout = true
	for i in 4:
		var lx := -5.0 + i * 3.3
		var lift := 1.0 if (i + step) % 2 == 0 else 0.0
		r.limb(origin + Vector2(lx, -5.0) * u, origin + Vector2(lx + (1.5 if i >= 2 else -1.5), -0.6 - lift) * u,
				1.6 * u, 1.4 * u, Raster.ramp_from(EchoModel.SUIT.lightened(0.2)))
	r.ellipse(origin + Vector2(0, -6.5) * u, 6.0 * u, 4.6 * u, 0.0, Raster.ramp_from(EchoModel.ARMOR))
	r.poly(PackedVector2Array([origin + Vector2(1.5, -8.0) * u, origin + Vector2(5.4, -8.0) * u,
			origin + Vector2(5.4, -6.0) * u, origin + Vector2(1.5, -6.0) * u]), Raster.ramp_from(EchoModel.VISOR),
			{"line": false, "shade": 2.0})
	r.limb(origin + Vector2(-1.5, -10.0) * u, origin + Vector2(-4.5, -13.5) * u, 1.4 * u, 1.0 * u,
			Raster.ramp_from(EchoModel.ACCENT))
	r.finish(EchoModel.OUTLINE)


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
		{"name": "mini", "cell": Vector2i(MINI_CELL_UNITS * s), "origin": MINI_ORIGIN_UNITS * s, "angles": [0.0, 1.0]},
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
