extends RefCounted
## ECLIPSE in high resolution (phase 17): the hidden rival, ARCA's anti-hunter
## prototype built on IX's frame, redrawn part by part like SABLE and ECHO (same line
## weight, cel shading and FaceKit face) from its 1x model (tools/sprites/eclipse_model.gd).
## What makes it itself is kept: graphite armor with crimson trim over a near-black
## suit, a crimson crescent crest swept back over an angular helmet, a masked face
## (faceplate over the mouth, glowing magenta eyes under a crimson V brow), spiked
## pauldrons, one stiff thruster vane on the back, the "eclipsed" chest core (a dark
## disc over a ring of light), heavy pointed boots, and a long-barrelled buster that
## replaces the near forearm while it aims ("cannon", drawn on its own canvas).
## It keeps its size against IX as the fight has always shown it (about 34 units to
## the helmet top, the heroes 48): its hitbox, body centre and shot line are gameplay.
##
## Two drawings: "eclipse" (phase 1) and "eclipse_limit" (phase 2 limiter release:
## trim, eyes and core run hot). Coordinates are design units (2 per world unit),
## the feet at FEET; rendered at UNIT texels per design unit (density 8, above the
## 7.66 device pixels per unit of the target screen).
##   godot --headless --path game -s res://tools/build_figures.gd

const Figure = preload("res://tools/sprites/figures/figure.gd")
const FaceKit = preload("res://tools/sprites/figures/face_kit.gd")

## Texels per design unit at SCALE 1, and how much larger than its drawing units the
## figure stands in the world: the old sheets' ECLIPSE (about 36 units to the helmet
## top, 42 to the crest tip, IX 41 / 44) is drawn here in drawing units 1 / SCALE of a
## world unit, rendered at UNIT * SCALE texels per design unit and written out at
## density DENSITY (texels per world unit).
const UNIT := 4.0
const SCALE := 1.06
const DENSITY := 8.0
const CANVAS := Vector2(84, 96)
const FEET := Vector2(40, 92)

const LAYERS := ["back", "far_arm", "far_leg", "body", "near_leg", "head", "near_arm"]
const LAYER_PARTS := {"back": ["vane"], "far_arm": ["f_fore", "f_upper", "f_pad"],
		"far_leg": ["f_thigh", "f_boot"], "body": ["torso"], "near_leg": ["n_thigh", "n_boot"],
		"head": ["head"], "near_arm": ["n_fore", "n_upper", "n_pad"]}

## Buster ("cannon" part, not in the layers): drawn pointing right with its pivot (the
## elbow it replaces the forearm from) at CANNON_AT on its canvas; the shot leaves at
## CANNON_TIP from the pivot. Design units.
const CANNON_AT := Vector2(10, 14)
const CANNON_TIP := Vector2(33.6, 2.4)

const LINE := "07050c"
const ARMOR := ["0b0912", "2e2a46", "524d72", "7f79a8", "c6c2ea"]
const PLATE := ["0b0912", "5a5282", "877ea8", "b6aed8", "eee9ff"]
const SUIT := ["07050c", "14111c", "25202f", "3a3449", "5a5172"]
const GLOVE := ["07050c", "1e1a28", "332d42", "4c4562", "726a90"]
const MASK := ["07050c", "1c1828", "2f2a42", "4a4466", "766e98"]
const DARK := ["040308", "0c0812", "120c1a", "1e1628", "2e2440"]
const TRIM := {"eclipse": ["2a0614", "7a1438", "c42a64", "f0608e", "ffc0d4"],
		"limit": ["3a0a22", "b02060", "ff4f96", "ff9cc4", "fff0f6"]}
## Glowing parts (eyes, core ring, muzzle, ear pin): [deep, mid, glow, hot, white].
const GLOW := {"eclipse": ["4a0a3a", "a8208a", "ff4fd8", "ffa8ee", "ffffff"],
		"limit": ["6a1450", "ff4fd8", "ffc4f2", "fff0fc", "ffffff"]}
const RING := {"eclipse": ["3a0a4a", "9a2ac0", "e05cff", "f0b0ff", "ffffff"],
		"limit": ["5a1a6a", "e05cff", "fbe9ff", "ffffff", "ffffff"]}
const SKIN := ["2a1c30", "8e7a98", "c4b6cc", "e8def0"]

## The face (FaceKit): where its origin (bridge of the nose at eye height) sits from
## head_at, and its size.
const FACE_AT := Vector2(0.4, -6.6)
const FACE_SCALE := 1.22

## Variant being drawn.
static var _v := "eclipse"


## Both drawings.
static func build() -> void:
	for v in ["eclipse", "limit"]:
		_v = v
		_build_one("eclipse" if v == "eclipse" else "eclipse_limit")


## World units (feet origin, y up negative) to design units on the canvas.
static func W(x: float, y: float) -> Vector2:
	return FEET + Vector2(x, y) * 2.0


static func _build_one(name: String) -> void:
	var f := Figure.new(CANVAS.x, CANVAS.y, FEET.y, UNIT * SCALE)
	f.outline = Color(LINE)
	# Both knees a little ahead of the hip-ankle line: the rig's leg IK bends each knee
	# the way the drawing does (a knee behind the line bends backwards), and the soles
	# end just above the ground row, so putting the feet on the floor (cutout_model.gd
	# settle()) hardly bends the standing legs.
	f.joints = {
		"pelvis": W(0.2, -16.5), "neck": W(0.3, -25.0), "head": W(0.5, -29.2),
		"n_shoulder": W(-2.4, -22.4), "n_elbow": W(-3.1, -17.5), "n_hand": W(-3.3, -13.0),
		"f_shoulder": W(2.8, -22.2), "f_elbow": W(3.6, -17.5), "f_hand": W(4.2, -13.2),
		"n_hip": W(-1.0, -16.0), "n_knee": W(-0.7, -10.7), "n_ankle": W(-1.6, -5.2),
		"f_hip": W(1.4, -16.0), "f_knee": W(2.5, -10.7), "f_ankle": W(2.0, -5.2),
	}
	f.head_at = W(0.4, -25.4)
	f.accessories = {
		"vane": {"layer": "back", "attach": "torso", "hinge": [35.0, 48.0]},
		"f_pad": {"layer": "far_arm", "attach": "torso", "hinge": [f.J("f_shoulder").x, f.J("f_shoulder").y]},
		"n_pad": {"layer": "near_arm", "attach": "torso", "hinge": [f.J("n_shoulder").x, f.J("n_shoulder").y]},
	}
	_vane(f)
	_arm(f, "f")
	_leg(f, "f")
	_torso(f)
	_leg(f, "n")
	_head(f)
	_arm(f, "n")
	_cannon(f)
	f.save(name, LAYERS, LAYER_PARTS)
	# figure.gd writes UNIT * SCALE * 2 texels per world unit: the figure is SCALE times
	# its drawing units in the world.
	var path := ProjectSettings.globalize_path("res://tools/sprites/art/%s.json" % name)
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	data["density"] = DENSITY
	var out := FileAccess.open(path, FileAccess.WRITE)
	out.store_string(JSON.stringify(data, " "))
	out.close()


static func _trim() -> Array:
	return Figure.ramp(TRIM[_v])


static func _glow() -> Array:
	return Figure.ramp(GLOW[_v])


static func _vane(f) -> void:
	var R := Figure.ramp
	# One stiff thruster vane angled down behind the back, its upper edge trimmed and a
	# vent glowing at the root.
	f.part("vane")
	f.poly([[36, 46.5], [25, 48.2], [17.5, 53.6], [19.4, 55.6], [27, 54.4], [35.6, 53.4]], R.call(ARMOR),
			{"shade": 0.5})
	f.poly([[36, 46.5], [25, 48.2], [17.5, 53.6], [18.6, 54.6], [25.6, 50.4], [35.8, 49.4]], _trim(),
			{"line": false, "shade": 2.0, "bevel": 0.5})
	f.stroke([[33.6, 51.6], [26.6, 52.4], [21.6, 54.4]], 0.35, ARMOR[0], {"alpha": 0.8})
	f.poly([[30.4, 50.6], [33.2, 50.2], [33.4, 52.6], [30.6, 53.0]], _glow(), {"flat": true, "line": false})


static func _arm(f, side: String) -> void:
	var R := Figure.ramp
	var far := side == "f"
	var k := func(rp: Array) -> Array: return Figure.far(rp) if far else rp
	var sh: Vector2 = f.J(side + "_shoulder")
	var el: Vector2 = f.J(side + "_elbow")
	var ha: Vector2 = f.J(side + "_hand")
	var armor: Array = k.call(R.call(ARMOR))
	var trim: Array = k.call(_trim())
	f.part(side + "_fore")
	var d := (ha - el).normalized()
	var n := Vector2(-d.y, d.x)
	if n.x < 0.0:
		n = -n
	f.ellipse(el, 2.8, 2.8, 0.0, k.call(R.call(SUIT)))
	# Angular gauntlet flaring to the wrist, a facet, a crimson cuff and a dark fist.
	f.limb(el + d * 1.0, ha, 6.2, 7.8, armor)
	f.ellipse(el.lerp(ha, 0.35) + n * 1.0, 1.8, 1.0, d.angle(), k.call(R.call(PLATE)), {"line": false, "bevel": 0.45})
	f.stroke([el + d * 1.6 - n * 1.3, ha - d * 3.0 - n * 1.9], 0.35, armor[0], {"alpha": 0.8})
	var bc := el.lerp(ha, 0.76)
	f.poly([bc - d * 1.1 - n * 4.0, bc - d * 1.1 + n * 4.0, bc + d * 1.1 + n * 4.3, bc + d * 1.1 - n * 4.3], trim,
			{"shade": 2.0, "bevel": 0.5})
	f.fist(ha + d * 2.2, d, 3.3, 2.9, k.call(R.call(GLOVE)))
	f.part(side + "_upper")
	f.limb(sh, el, 5.4, 4.8, k.call(R.call(SUIT)))
	f.rings(sh, el, 5.4, 4.8, [0.55, 0.75], (k.call(R.call(SUIT)) as Array)[3], 0.3)
	# Spiked pauldron (its own part, it stays on the shoulder while the buster aims):
	# an angular guard with a spike swept back and up, a facet and a crimson rim.
	f.part(side + "_pad")
	var o := sh
	if far:
		f.poly([o + Vector2(-3.5, -4.0), o + Vector2(2.5, -5.0), o + Vector2(5.5, -1.5), o + Vector2(4.5, 3.0),
				o + Vector2(-2.5, 3.0)], armor)
		f.poly([o + Vector2(2.0, -4.4), o + Vector2(4.0, -8.6), o + Vector2(4.6, -3.0)], armor)
		f.poly([o + Vector2(-2.5, 2.0), o + Vector2(4.6, 2.0), o + Vector2(4.4, 3.8), o + Vector2(-2.5, 3.8)], trim)
	else:
		# Smaller than the far one's reach so the chest and its core stay in view: the
		# guard sits back on the shoulder, the spike swept back and up past the vane.
		var q := func(x: float, y: float) -> Vector2: return o + Vector2(x * 0.8 - 1.0, y * 0.8 - 0.4)
		f.poly([q.call(-7.5, -2.0), q.call(-4.0, -5.6), q.call(2.0, -6.2), q.call(6.0, -2.6), q.call(6.0, 2.6),
				q.call(0.5, 5.4), q.call(-6.5, 3.8)], armor)
		f.poly([q.call(-5.0, -4.4), q.call(-13.6, -9.0), q.call(-7.4, -1.4)], armor, {"shade": 0.6})
		f.poly([q.call(-3.6, -4.4), q.call(1.6, -5.2), q.call(4.4, -2.6), q.call(-1.4, -1.4)], R.call(PLATE),
				{"line": false, "bevel": 0.5})
		f.stroke([q.call(-6.0, 0.2), q.call(-0.4, 1.6), q.call(5.0, -0.6)], 0.35, ARMOR[0])
		f.poly([q.call(-6.5, 2.6), q.call(0.5, 4.2), q.call(6.0, 1.4), q.call(6.0, 2.8), q.call(0.5, 5.8),
				q.call(-6.6, 4.2)], trim, {"bevel": 0.5})
		f.stroke([q.call(-6.0, 3.2), q.call(0.5, 4.8), q.call(5.4, 2.1)], 0.3, TRIM[_v][4], {"alpha": 0.8})


static func _leg(f, side: String) -> void:
	var R := Figure.ramp
	var far := side == "f"
	var k := func(rp: Array) -> Array: return Figure.far(rp) if far else rp
	var hip: Vector2 = f.J(side + "_hip")
	var knee: Vector2 = f.J(side + "_knee")
	var ankle: Vector2 = f.J(side + "_ankle")
	var armor: Array = k.call(R.call(ARMOR))
	var plate: Array = k.call(R.call(PLATE))
	var trim: Array = k.call(_trim())
	f.part(side + "_thigh")
	var td := (knee - hip).normalized()
	var tn := Vector2(-td.y, td.x)
	if tn.x < 0.0:
		tn = -tn
	f.limb(hip, knee, 8.0, 6.6, k.call(R.call(SUIT)))
	f.rings(hip, knee, 8.0, 6.6, [0.84, 0.94], (k.call(R.call(SUIT)) as Array)[3], 0.3)
	f.limb(hip + td * 2.6 + tn * 0.6, hip + td * 8.6 + tn * 0.6, 6.0, 4.8, armor, {"shade": 0.3})
	f.stroke([hip + td * 3.2 + tn * 2.4, hip + td * 8.2 + tn * 2.0], 0.35, armor[4], {"alpha": 0.6})
	f.part(side + "_boot")
	var d := (ankle - knee).normalized()
	var bn := Vector2(-d.y, d.x)
	if bn.x < 0.0:
		bn = -bn
	# Shin: a heavy greave widening to the boot, a pale front plate.
	f.limb(knee + d * 1.5, ankle, 7.0, 7.6, armor)
	f.limb(knee + d * 4.0 + bn * 1.6, ankle - d * 2.6 + bn * 1.8, 2.6, 2.2, plate,
			{"line": false, "spec": false, "shade": 2.0, "bevel": 0.5})
	# Knee guard with a short forward spike.
	f.poly([knee + Vector2(-3.2, -2.8), knee + Vector2(1.4, -4.0), knee + Vector2(5.8, -1.4),
			knee + Vector2(2.8, 2.0), knee + Vector2(-3.0, 2.4)], armor)
	f.poly([knee + Vector2(-0.8, -3.0), knee + Vector2(1.6, -3.4), knee + Vector2(3.8, -1.6), knee + Vector2(0.9, -0.8)],
			plate, {"line": false, "bevel": 0.45})
	# Boot: crimson cuff, a big angular foot to a pointed toe, a crimson instep
	# stripe, a dark sole and a heel spur.
	f.poly([ankle + Vector2(-4.2, -3.4), ankle + Vector2(4.4, -3.4), ankle + Vector2(4.6, -1.0),
			ankle + Vector2(-4.4, -1.0)], trim, {"bevel": 0.5})
	f.stroke([ankle + Vector2(-3.8, -2.9), ankle + Vector2(4.0, -2.9)], 0.3, TRIM[_v][4], {"alpha": 0.8})
	f.poly([ankle + Vector2(-5.4, -1.2), ankle + Vector2(4.4, -1.2), ankle + Vector2(8.0, 2.55),
			ankle + Vector2(14.4, 6.73), ankle + Vector2(14.2, 9.46), ankle + Vector2(-6.6, 9.46),
			ankle + Vector2(-7.0, 3.64)], armor)
	f.poly([ankle + Vector2(0.4, -0.6), ankle + Vector2(4.2, -0.6), ankle + Vector2(8.6, 3.28), ankle + Vector2(4.6, 3.28)],
			trim, {"bevel": 0.5})
	f.poly([ankle + Vector2(-4.4, 0.55), ankle + Vector2(-0.6, 0.55), ankle + Vector2(-1.2, 5.1),
			ankle + Vector2(-4.8, 5.1)], plate, {"line": false, "bevel": 0.45})
	f.poly([ankle + Vector2(-6.6, 7.83), ankle + Vector2(14.3, 7.83), ankle + Vector2(14.2, 9.46),
			ankle + Vector2(-6.6, 9.46)], k.call(R.call(SUIT)), {"line": false, "bevel": 0.4})
	f.stroke([ankle + Vector2(-6.9, 7.83), ankle + Vector2(14.0, 7.83)], 0.3, armor[0])
	f.stroke([ankle + Vector2(9.0, 3.82), ankle + Vector2(7.6, 7.64)], 0.35, armor[0], {"alpha": 0.8})
	f.poly([ankle + Vector2(-6.6, 2.18), ankle + Vector2(-10.4, 6.01), ankle + Vector2(-6.6, 7.64)], plate)


static func _torso(f) -> void:
	var R := Figure.ramp
	f.part("torso")
	var nk: Vector2 = f.J("neck")
	f.limb(nk + Vector2(0, -1), nk + Vector2(0, 6), 6.0, 7.0, R.call(SUIT))
	# Waist: undersuit with segmented dark plates.
	f.poly([[35.4, 54], [45.6, 54], [44.8, 61], [36.2, 61]], R.call(SUIT))
	for i in 2:
		var y := 55.2 + i * 2.4
		f.poly([[38.6, y], [44.6, y], [44.4, y + 1.7], [38.8, y + 1.7]], R.call(MASK), {"line": false, "spec": false,
				"bevel": 0.45})
	# Chest: wide and angular, a dark side plane at the back, a pale plate over the
	# chest and the eclipsed core in it.
	f.poly([[31.6, 47.2], [37.0, 44.6], [46.0, 44.4], [51.2, 47.2], [51.8, 51.6], [48.2, 56.0], [40.6, 57.2],
			[34.2, 56.0], [31.4, 51.8]], R.call(ARMOR))
	f.poly([[31.8, 47.6], [35.6, 46.2], [36.6, 55.8], [33.2, 54.6]], R.call(MASK), {"line": false})
	f.stroke([[35.8, 46.2], [36.8, 56.0]], 0.35, ARMOR[0])
	f.poly([[38.8, 45.8], [46.0, 45.6], [50.2, 48.0], [49.6, 51.6], [44.6, 53.0], [39.2, 52.0]], R.call(PLATE),
			{"shade": 0.7})
	f.stroke([[39.6, 52.2], [44.6, 53.4], [49.4, 51.8]], 0.3, PLATE[1])
	_core(f, Vector2(44.4, 49.4), 2.6)
	# High collar: graphite sides and a crimson band with a pale top edge.
	f.poly([[35.0, 41.6], [45.8, 41.6], [47.4, 45.4], [34.4, 45.4]], R.call(ARMOR))
	f.poly([[35.0, 43.2], [46.4, 43.2], [47.4, 45.6], [34.4, 45.6]], _trim(), {"bevel": 0.5})
	f.stroke([[35.4, 43.7], [46.2, 43.7]], 0.3, TRIM[_v][4], {"alpha": 0.8})
	# Belt with a crimson buckle; hip plates.
	f.poly([[33.8, 59.0], [47.0, 59.0], [47.0, 62.0], [33.8, 62.0]], R.call(PLATE), {"shade": 2.0})
	f.poly([[40.4, 58.4], [44.8, 58.4], [44.8, 62.6], [40.4, 62.6]], _trim(), {"bevel": 0.45})
	f.dot(Vector2(42.6, 60.4), GLOW[_v][2], 0.55)
	f.poly([[42.0, 62.2], [48.0, 62.2], [47.0, 67.0], [42.8, 67.0]], R.call(ARMOR))
	f.stroke([[43.0, 64.8], [47.2, 64.8]], 0.3, ARMOR[0], {"alpha": 0.8})
	f.poly([[32.6, 62.0], [37.4, 62.0], [37.0, 66.4], [33.2, 65.8]], Figure.far(R.call(ARMOR), 0.12))


## The eclipsed core: a ring of light with a dark disc moved forward over it.
static func _core(f, c: Vector2, r: float) -> void:
	var R := Figure.ramp
	var ring: Array = R.call(RING[_v])
	f.ellipse(c, r, r, 0.0, ring, {"bevel": 0.5, "line_w": 0.4, "spec": false})
	f.ellipse(c + Vector2(0.7, -0.45) * r / 2.6, r * 0.66, r * 0.66, 0.0, R.call(DARK),
			{"line": false, "bevel": 0.3, "spec": false})
	f.dot(c + Vector2(-1.5, 1.0) * r / 2.6, RING[_v][4], 0.35)


static func _head(f) -> void:
	var R := Figure.ramp
	f.part("head")
	# Face origin: the bridge of the nose at eye height (FaceKit); everything on the
	# head is placed from it.
	var o: Vector2 = f.head_at + FACE_AT
	var at := func(pts: Array) -> Array: return Figure.rel(o, pts)
	var trim: Array = _trim()
	# Crescent crest on the helmet: one thick crimson crescent lying on its back, a
	# short tip rising over the brow and a long one swept back; its lower half is hidden
	# in the shell drawn over it.
	f.poly(at.call([[8.2, -20.0], [5.0, -16.6], [1.0, -15.8], [-4.0, -16.0], [-9.0, -17.4], [-14.0, -20.2],
			[-21.6, -24.6], [-17.4, -17.6], [-14.2, -12.6], [-8.0, -9.2], [0.0, -9.0], [5.6, -10.6], [8.8, -14.6]]),
			trim, {"shade": 0.35})
	f.stroke(at.call([[7.2, -18.0], [4.4, -15.8], [0.6, -15.0], [-4.2, -15.2], [-9.2, -16.6], [-17.0, -21.6]]),
			[0.2, 0.35, 0.4, 0.4, 0.3, 0.15], TRIM[_v][4], {"alpha": 0.7})
	f.stroke(at.call([[-19.6, -21.8], [-16.4, -17.2], [-14.2, -14.0]]), [0.15, 0.35, 0.35], TRIM[_v][1], {"alpha": 0.9})
	# Helmet shell: tall and angular like the old sheets' block helmet, flat facets and
	# no dome; a darker nape under a seam, a lit top facet.
	f.poly(at.call([[5.6, -3.8], [6.6, -7.0], [5.4, -10.8], [1.2, -12.8], [-5.0, -12.8], [-10.4, -10.6],
			[-13.6, -6.2], [-13.8, -1.2], [-12.2, 3.0], [-9.6, 5.6], [-4.6, 5.0], [0.0, 0.0]]), R.call(ARMOR),
			{"shade": 0.3})
	f.shade(at.call([[-7.8, -5.8], [-11.0, -4.6], [-14.2, -2.4], [-13.2, 3.0], [-10.0, 6.0], [-6.0, 5.6]]), ARMOR[1])
	f.stroke(at.call([[-7.8, -5.8], [-11.0, -4.6], [-13.6, -2.6]]), 0.4, ARMOR[0])
	f.shade(at.call([[0.6, -12.4], [-5.0, -12.4], [-10.0, -10.4], [-6.4, -10.2], [-1.0, -11.0]]), ARMOR[4],
			{"alpha": 0.75})
	f.stroke(at.call([[-5.6, -12.6], [-7.6, -6.2]]), 0.35, ARMOR[0], {"alpha": 0.85})
	f.stroke(at.call([[-10.2, -10.4], [-9.4, -6.0]]), 0.3, ARMOR[0], {"alpha": 0.7})
	# Face in the opening under the V brow; the brow's shadow over the eyes.
	FaceKit.draw(f.r, o, {
		"scale": FACE_SCALE, "skin": SKIN, "iris": [GLOW[_v][0], GLOW[_v][2], GLOW[_v][3]],
		"white": ["e4dcf0", "8e82a6"], "lash": "0c0814", "scowl": 1.6, "lid": 1.3, "eye_h": 0.92,
		"look": Vector2(0.25, 0.0), "mouth": -0.2,
		"window": Figure._pv(at.call([[-9, -6.4], [1.0, -3.4], [7, -6.0], [9, 9], [-9, 9]])),
		"shadow": Figure._pv(at.call([[-9, -9], [9, -9], [9, -3.6], [5.8, -3.6], [1.0, -1.0], [-3.0, -2.6],
				[-7.6, -4.0], [-9, -4.0]])),
	})
	# Faceplate over the mouth and jaw: the masked half of the face, two vent slits and
	# a crimson line along its top edge.
	f.poly(at.call([[-5.8, 2.2], [-1.2, 2.6], [1.4, 3.4], [4.6, 2.0], [4.6, 3.8], [3.2, 5.6], [1.8, 7.0],
			[-1.8, 6.6], [-5.6, 4.2]]), R.call(MASK), {"shade": 0.4, "bevel": 0.6})
	f.stroke(at.call([[-5.4, 2.5], [-1.2, 2.9], [1.4, 3.7], [4.4, 2.3]]), 0.3, TRIM[_v][2])
	f.stroke(at.call([[1.6, 4.6], [3.6, 4.0]]), 0.35, MASK[0])
	f.stroke(at.call([[1.2, 5.6], [3.0, 5.1]]), 0.35, MASK[0])
	# Angular cheek guard with the hex ear disc and its glowing pin.
	f.poly(at.call([[-6.8, -4.6], [-5.6, 0.6], [-5.0, 4.2], [-7.4, 5.2], [-10.8, 4.4], [-12.0, 1.0], [-10.8, -3.4]]),
			R.call(ARMOR), {"shade": 0.5})
	f.poly(at.call([[-11.0, 0.4], [-10.0, -1.8], [-7.6, -1.9], [-6.4, 0.4], [-7.5, 2.7], [-9.9, 2.8]]), R.call(PLATE),
			{"bevel": 0.5})
	f.dot(o + Vector2(-8.7, 0.45), GLOW[_v][0], 0.75)
	f.dot(o + Vector2(-8.7, 0.45), GLOW[_v][2], 0.5)
	f.dot(o + Vector2(-8.9, 0.2), "ffffff", 0.18)
	# Forehead plate with a centre ridge up to the crest, then the crimson V brow over
	# the eyes, sharp at the nose, the small eclipsed gem at its point.
	f.poly(at.call([[-8.4, -8.0], [1.0, -4.4], [6.9, -7.6], [5.2, -10.4], [0.8, -12.2], [-6.6, -10.8]]),
			R.call(ARMOR), {"shade": 0.45, "bevel": 0.6})
	f.shade(at.call([[0.9, -12.0], [1.7, -11.7], [1.5, -4.4], [0.8, -4.6]]), ARMOR[4], {"alpha": 0.8})
	f.stroke(at.call([[0.7, -11.8], [0.5, -4.8]]), 0.3, ARMOR[0], {"alpha": 0.8})
	f.shade(at.call([[-6.2, -10.4], [0.4, -11.8], [0.4, -5.0], [-6.8, -8.2]]), ARMOR[3], {"alpha": 0.5})
	f.poly(at.call([[-8.2, -6.0], [-3.4, -3.8], [1.0, -1.7], [3.9, -3.4], [6.6, -5.2], [7.1, -7.8], [1.0, -4.3],
			[-8.6, -8.4]]), trim, {"line_w": 0.45, "bevel": 0.5})
	f.stroke(at.call([[-7.8, -7.8], [1.0, -3.7], [6.4, -7.3]]), 0.3, TRIM[_v][4], {"alpha": 0.7})
	var gem := o + Vector2(1.0, -3.2)
	f.ellipse(gem, 1.1, 1.1, 0.0, R.call(RING[_v]), {"bevel": 0.3, "line_w": 0.3, "spec": false})
	f.ellipse(gem + Vector2(0.3, -0.2), 0.66, 0.66, 0.0, R.call(DARK), {"line": false, "bevel": 0.2, "spec": false})


## The buster (aiming): a long angular cannon that replaces the forearm, pointing
## right from its pivot (the elbow): rear cap, armored body with a crimson fin and
## bands, a dark under-rail, the barrel and a glowing muzzle at CANNON_TIP.
static func _cannon(f) -> void:
	var R := Figure.ramp
	f.part("cannon")
	var e := CANNON_AT
	var at := func(pts: Array) -> Array: return Figure.rel(e, pts)
	var trim: Array = _trim()
	f.ellipse(e, 3.0, 3.0, 0.0, R.call(SUIT))
	f.poly(at.call([[-2.2, -3.6], [3.0, -4.8], [20.4, -4.8], [24.0, -2.8], [24.0, 6.2], [20.0, 7.2], [-1.4, 6.4],
			[-3.0, 2.0]]), R.call(ARMOR), {"shade": 0.45})
	f.poly(at.call([[0.0, 4.2], [24.0, 4.2], [24.0, 6.2], [20.0, 7.2], [0.0, 6.6]]), R.call(SUIT),
			{"shade": 2.0, "bevel": 0.4})
	f.poly(at.call([[4.0, -4.6], [0.6, -9.0], [11.0, -4.8]]), trim, {"bevel": 0.5})
	for x in [6.4, 13.6]:
		f.poly(at.call([[x, -4.8], [x + 2.4, -4.8], [x + 2.4, 4.2], [x, 4.2]]), trim,
				{"line": false, "shade": 2.0, "bevel": 0.45})
	f.poly(at.call([[2.6, -3.4], [19.6, -3.4], [21.4, -2.2], [3.4, -1.8]]), R.call(PLATE), {"line": false, "bevel": 0.4})
	f.stroke(at.call([[1.4, 1.6], [22.6, 1.6]]), 0.35, ARMOR[0], {"alpha": 0.7})
	# Barrel and muzzle.
	f.poly(at.call([[23.4, -1.6], [32.6, -1.2], [32.6, 5.8], [23.4, 6.2]]), R.call(PLATE), {"shade": 0.5})
	f.stroke(at.call([[25.4, -1.4], [25.4, 6.0]]), 0.35, PLATE[1])
	var tip := e + CANNON_TIP
	f.ellipse(tip, 1.6, 3.2, 0.0, R.call(DARK), {"bevel": 0.3, "spec": false})
	f.ellipse(tip + Vector2(0.3, 0.0), 0.9, 2.0, 0.0, _glow(), {"flat": true, "line": false})
	f.dot(tip + Vector2(0.2, -0.8), "ffffff", 0.3)
