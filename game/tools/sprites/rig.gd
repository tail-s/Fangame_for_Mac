extends RefCounted
## 2D skeleton shared by all three characters (side view, facing right, y down,
## origin = between the feet on the ground). A pose is a Dictionary of angles in
## radians; missing keys use the standing pose. Limb angles: 0 = straight down,
## positive = swung forward.
##   root  Vector2   pelvis offset            lean  torso tilt (+ forward)
##   head  head tilt on top of lean
##   nh nk nf   near hip / knee bend / foot tilt (world, + toe up)
##   fh fk ff   far leg
##   ns ne      near shoulder / elbow bend      fs fe   far arm
##   wing       0..1 wing spread (Aero / Ultimate body)
##   flow       cape / coat swing backwards in radians (speed, falling)
## Attack poses (phase 17, anims.gd):
##   dlean      added to lean (a shooting stance on top of a drawing's own idle lean)
##   head_abs   head angle in the world (overrides lean + head: the head aimed level)
##   head_aim   the same for an upright drawn head (cutout models add their drawing's
##              own head tilt and pass head_abs)
##   spin       the whole figure turned about SPIN_CENTRE (air spin slash), + = clockwise

const THIGH := 5.5
const SHIN := 5.5
const ANKLE := 5.0   # ankle height above the sole
const TORSO := 8.5
const NECK := 4.2
const UPPER := 4.5
const FORE := 4.5
const PELVIS_Y := -16.5

## Body scale per character (ECHO is smaller).
var scale := 1.0
## Proportions; a model can override them with a RIG constant (see configure()).
## The player heroes use the long-legged heroic build (HERO), the boss keeps the
## defaults its muzzle offsets were measured on.
var thigh := THIGH
var shin := SHIN
var torso := TORSO
var pelvis_y := PELVIS_Y
## Shoulder x offsets across the torso (+ = towards the facing side).
var near_sx := 0.8
var far_sx := -1.2
## How far below the neck the shoulders sit.
var shoulder_drop := 2.2
## Hip x offsets across the pelvis (+ = towards the facing side).
var near_hx := 0.6
var far_hx := -0.6
## Multiplies the x of IK ankle targets (wider stance and stride for longer legs).
var stance := 1.0
## Arm bones, neck and hip height below the pelvis (a drawing can bring its own).
var upper := UPPER
var fore := FORE
var neck := NECK
var hip_y := 0.5

## Heroic build: longer legs that stay a little bent when standing (pelvis lower
## than the full leg length), a longer torso and broad shoulders with the near
## shoulder over the back half of the chest, so the chest faces the viewer.
## Shoulders sit low between the neck and chest (the head nests between them), which
## also keeps the weapon arms near the height the shots leave from.
const HERO := {"thigh": 6.0, "shin": 6.5, "torso": 9.2, "pelvis_y": -17.0, "near_sx": -3.4, "far_sx": 4.2,
		"shoulder_drop": 3.0, "stance": 1.4}


## Applies a model's RIG / RIG_SCALE constants.
func configure(model) -> void:
	var consts: Dictionary = model.get_script().get_script_constant_map()
	scale = consts.get("RIG_SCALE", 1.0)
	var r: Dictionary = consts.get("RIG", {})
	for k in r:
		set(k, r[k])


static func limb_dir(a: float) -> Vector2:
	return Vector2(sin(a), cos(a))


func joints(pose: Dictionary, origin: Vector2) -> Dictionary:
	var s := scale
	var j := {}
	var lean: float = pose.get("lean", 0.0) + pose.get("dlean", 0.0)
	j.lean = lean
	# head_aim: the head's world angle for an upright drawn head (a cutout model turns
	# it into head_abs with its drawing's own head tilt).
	j.head_angle = pose.get("head_abs", pose.get("head_aim", lean + pose.get("head", 0.0)))
	j.pelvis = origin + (Vector2(0, pelvis_y) * s) + pose.get("root", Vector2.ZERO)
	var up := Vector2(0, -1).rotated(lean)
	j.up = up
	j.neck = j.pelvis + up * torso * s
	j.head = j.neck + Vector2(0, -1).rotated(j.head_angle) * neck * s
	for side in ["n", "f"]:
		var hx := near_hx if side == "n" else far_hx
		var hip: Vector2 = j.pelvis + Vector2(hx, hip_y) * s
		var knee: Vector2
		var ankle: Vector2
		var ka: float
		if pose.has(side + "a"):
			# IK: ankle target (relative to the origin), knee bends forward.
			var ik: Vector2 = pose[side + "a"]
			var target: Vector2 = origin + Vector2(ik.x * stance, ik.y) * s
			var a := thigh * s
			var b := shin * s
			var to := target - hip
			var d := clampf(to.length(), 0.5, a + b - 0.05)
			var cos_h := clampf((a * a + d * d - b * b) / (2.0 * a * d), -1.0, 1.0)
			var base := to.normalized()
			var t1 := base.rotated(acos(cos_h))
			var t2 := base.rotated(-acos(cos_h))
			var thigh := t1 if t1.x > t2.x else t2
			knee = hip + thigh * a
			ankle = hip + base * d
			var sd := (ankle - knee).normalized()
			ka = atan2(sd.x, sd.y)
		else:
			var ha: float = pose.get(side + "h", 0.0)
			ka = ha - pose.get(side + "k", 0.0)
			knee = hip + limb_dir(ha) * thigh * s
			ankle = knee + limb_dir(ka) * shin * s
		j[side + "_hip"] = hip
		j[side + "_knee"] = knee
		j[side + "_ankle"] = ankle
		j[side + "_shin_angle"] = ka
		j[side + "_foot"] = pose.get(side + "f", 0.0)
		var sx := near_sx if side == "n" else far_sx
		var shoulder: Vector2 = j.pelvis + (up * (torso - shoulder_drop) + up.orthogonal() * -sx) * s
		var sa: float = lean + pose.get(side + "s", 0.0)
		var ea: float = sa + pose.get(side + "e", 0.0)
		var elbow := shoulder + limb_dir(sa) * upper * s
		var hand := elbow + limb_dir(ea) * fore * s
		j[side + "_shoulder"] = shoulder
		j[side + "_elbow"] = elbow
		j[side + "_hand"] = hand
		j[side + "_fore_angle"] = ea
	j.wing = pose.get("wing", 0.0)
	j.flow = pose.get("flow", 0.0)
	j.scale = s
	var spin: float = pose.get("spin", 0.0)
	if spin != 0.0:
		_spin(j, spin, j.pelvis + j.up * torso * s * SPIN_CENTRE)
	return j


## How far up the torso (0 = pelvis, 1 = neck) the figure turns in a spin.
const SPIN_CENTRE := 0.35


## Every joint keeps its place on the figure: positions turn about `centre` (clockwise
## on screen for + spin), the torso's up vector with them; lean-style angles (+ =
## forward of up) grow with the spin, limb angles (+ = forward of down) shrink.
static func _spin(j: Dictionary, spin: float, centre: Vector2) -> void:
	for key in j:
		if typeof(j[key]) != TYPE_VECTOR2:
			continue
		if key == "up":
			j[key] = (j[key] as Vector2).rotated(spin)
		else:
			j[key] = centre + ((j[key] as Vector2) - centre).rotated(spin)
	for key in ["lean", "head_angle"]:
		j[key] = float(j[key]) + spin
	for key in ["n_shin_angle", "f_shin_angle", "n_fore_angle", "f_fore_angle"]:
		j[key] = float(j[key]) - spin
