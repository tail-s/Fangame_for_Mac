extends "res://tools/sprites/cutout_model.gd"
## ECLIPSE (hidden boss): the part-by-part drawings of tools/sprites/figures/
## eclipse_figure.gd ("eclipse" phase 1, "eclipse_limit" phase 2), cut into parts and
## posed on the shared pose table like the heroes; tools/export_rigs.gd writes
## art/characters/eclipse/rig.json and the boss (scripts/enemies/eclipse.gd) poses the
## parts at run time. Its buster arm: the near upper arm swung forward and the cannon
## (a part of its own, drawn once pointing right) in place of the forearm, placed so
## the muzzle sits on the line its shots leave from (SHOT) in the standing pose.
## The old 1x frame-sheet model (eclipse_model.gd) stays for the frame-sheet bake.

const EclipseFigure = preload("res://tools/sprites/figures/eclipse_figure.gd")
## Design units of the figure per world unit: figure.gd's 2, the figure standing
## EclipseFigure.SCALE times larger in the world.
const DESIGN_PER_WORLD := 2.0 / EclipseFigure.SCALE

## Pose space of rig.gd / anims.gd per world unit (bone lengths come from the drawing).
## stance 1: the strides of the 1x boss (the heroes' 2 is for their longer legs).
const RIG_SCALE := 2.0
const RIG := {"stance": 1.0}

const LAYERS := ["back", "far_arm", "far_leg", "body", "near_leg", "head", "near_arm"]
const VARIANTS := ["eclipse", "limit"]
const LAYER_SLOT := {"back": "body", "far_arm": "arm", "far_leg": "leg", "body": "body",
		"near_leg": "leg", "head": "head", "near_arm": "arm"}
const OUTLINE := Color("07050c")

## Where eclipse.gd's shots leave, world units from the feet facing right: its MUZZLE
## (16.5, -2) from the body centre, H = 13 above the feet.
const SHOT := Vector2(16.5, -15.0)
## Search range for the buster pose: the upper arm's swing forward from straight down,
## and the cannon's tilt (+ = down), radians.
const SWING_RANGE := [0.0, 1.4]
const TILT_RANGE := [-0.25, 0.25]

var _lay := {}


func _art_name(v: String) -> String:
	return "eclipse" if v == "eclipse" else "eclipse_limit"


func weapon() -> String:
	return "buster"


## Parts of the legs that touch the floor.
const LEG_PARTS := ["n_thigh", "n_boot", "f_thigh", "f_boot"]


## The idle frames stand on the drawing's own legs, the boots flat on the floor. The
## shared settle() puts a standing foot down by bending its knee until the boot's lowest
## point is on the floor, and the boot turns with the shin (no ankle joint): under
## ECLIPSE's short legs the long boots tip toe-down as the knee bends, so that ends in a
## deep crouch on tiptoe. Here the idle frames keep the legs at the drawing's angles
## (variant_joints()) and the whole frame comes up or down onto the floor instead: the
## shared idle's root bob goes, the arms' sway stays. Every other frame is settled as
## for the heroes.
func settle(v: String, joints: Array, frames: Array, idle_frames: Array, ground: Array, rest: Array,
		chains := []) -> Array:
	var out: Array = super(v, joints, frames, idle_frames, ground, rest, chains)
	for fi in idle_frames:
		if not ground[fi]:
			continue
		var j: Dictionary = (joints[fi] as Dictionary).duplicate()
		var low := lowest_of(v, j, LEG_PARTS)
		if not is_finite(low):
			continue
		var shift := Vector2(0.0, -(low - SOLE_SINK) * pose_scale())
		for key in j:
			if typeof(j[key]) == TYPE_VECTOR2 and key != "up":
				j[key] = (j[key] as Vector2) + shift
		out[fi] = j
	return out


## Buster pose for the drawing's standing pose, in art texels from the near shoulder:
## {el: elbow, rot: cannon tilt, tip: muzzle}. The swing and tilt that put the muzzle
## nearest SHOT (ties: the levellest cannon).
func _layout(v: String) -> Dictionary:
	if _lay.has(v):
		return _lay[v]
	var k := density(v)
	var j: Dictionary = _cutout(v).joints
	var unit := k / DESIGN_PER_WORLD
	# The rig's feet origin: under the pelvis, on the ground row.
	var feet := Vector2((j.pelvis as Vector2).x, float(data(v).ground))
	var sh: Vector2 = j.n_shoulder
	var upper: float = (j.n_elbow as Vector2).distance_to(sh)
	var t := EclipseFigure.CANNON_TIP * unit
	var target := feet + SHOT * k - sh
	var best := {"cost": INF}
	for ai in 141:
		var a := lerpf(SWING_RANGE[0], SWING_RANGE[1], ai / 140.0)
		var el := Vector2(sin(a), cos(a)) * upper
		for ri in 51:
			var r := lerpf(TILT_RANGE[0], TILT_RANGE[1], ri / 50.0)
			var tip := el + t.rotated(r)
			var cost := tip.distance_to(target) / k + absf(r) * 0.5
			if cost < float(best.cost):
				best = {"cost": cost, "el": el, "rot": r, "tip": tip}
	_lay[v] = best
	return best


func weapon_tip(v: String) -> Vector2:
	return _layout(v).tip


func arm_rig(v: String) -> Dictionary:
	var c = _cutout(v)
	var lay := _layout(v)
	# The cannon over the upper arm; the pauldron stays on the torso, over both.
	return {"parts": [
		{"name": "n_upper", "at": Vector2.ZERO, "rot": c.part_rotation("n_upper", lay.el)},
		{"name": "cannon", "at": lay.el, "rot": lay.rot},
	], "keep": ["n_pad"]}


## The cannon, cut from its own canvas in the parts atlas (pivot: the elbow).
func extra_parts(v: String) -> Array:
	var d := data(v)
	var names: Array = d.parts
	var i := names.find("cannon")
	if i < 0:
		return []
	var atlas := Image.load_from_file(art_path(_art_name(v) + "_parts.png"))
	atlas.convert(Image.FORMAT_RGBA8)
	var w: int = atlas.get_width() / names.size()
	var img := atlas.get_region(Rect2i(i * w, 0, w, atlas.get_height()))
	var unit := density(v) / DESIGN_PER_WORLD
	return [{"name": "cannon", "img": img, "pivot": EclipseFigure.CANNON_AT * unit}]
