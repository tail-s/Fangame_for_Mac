extends RefCounted
## ECHO in high resolution (phase 17; the shapes of the phase 15 remodel): a compact
## gunner in teal plate over a navy suit with purple trim, a purple diamond core,
## chunky teal boots, a purple scarf trailing from the collar and a pistol in each
## hand (drawn in the forearm parts). The head is a three-quarter view with a face in
## the style of the 32-bit era hero art (FaceKit): spiky violet hair swept back, gold
## goggles pushed up over it, a teal ear headset with a mic boom and violet eyes.
## Coordinates are design units (2 per world unit); figure.gd renders them at density 6.

const Figure = preload("res://tools/sprites/figures/figure.gd")
const FaceKit = preload("res://tools/sprites/figures/face_kit.gd")

const LAYERS := ["back", "far_arm", "far_leg", "body", "near_leg", "head", "near_arm"]
const LAYER_PARTS := {"back": ["scarf"], "far_arm": ["f_fore", "f_upper", "f_pad"],
		"far_leg": ["f_thigh", "f_boot"], "body": ["torso"], "near_leg": ["n_thigh", "n_boot"],
		"head": ["head"], "near_arm": ["n_fore", "n_upper", "n_pad"]}

const TEAL := ["0a221e", "176350", "2a9a7a", "62d0a8", "c6f6e2"]
const PLATE := ["0a221e", "2a9a7a", "86dcbc", "d0f8e8", "ffffff"]
const DARK := ["0a1a1c", "123c38", "1e5a50", "2f8e78", "4fcf98"]
const SUIT := ["0a0f22", "1a2444", "2b3a5e", "3f5284", "5c72aa"]
const PURPLE := ["2a1848", "6a48b0", "a77ef0", "d4bcff", "f4ecff"]
const GOLD := ["4a2e08", "b07a1c", "f0b84a", "ffe09a", "fff8e0"]
const GUN := ["0c1024", "262e4a", "3a4466", "5a668e", "8a96c0"]
const HAIR := ["1c0f34", "5a3a96", "8a66d0", "b89cf0", "efe6ff"]

## The face (FaceKit): where its origin (bridge of the nose at eye height) sits from
## head_at, and its colours.
const FACE_AT := Vector2(0.2, -6.9)
const FACE := {"scale": 1.2, "iris": ["2a1848", "6a48b0", "b78af3"], "scowl": 0.65, "brows": "2e1a52",
		"top": -4.0}


static func build() -> void:
	var f := Figure.new(72, 102, 100)
	f.outline = Color("0c1426")
	f.joints = {
		"neck": Vector2(37, 41), "head": Vector2(38, 30), "pelvis": Vector2(36, 61),
		"n_shoulder": Vector2(29, 46), "n_elbow": Vector2(26, 55), "n_hand": Vector2(25, 64),
		"f_shoulder": Vector2(45, 47), "f_elbow": Vector2(48, 55), "f_hand": Vector2(50, 63),
		"n_hip": Vector2(32, 63), "n_knee": Vector2(28, 78), "n_ankle": Vector2(25, 92),
		"f_hip": Vector2(40, 63), "f_knee": Vector2(44, 78), "f_ankle": Vector2(46, 92),
	}
	f.head_at = Vector2(37, 40)
	f.accessories = {
		"scarf": {"layer": "back", "attach": "torso", "hinge": [33, 43], "move": "flow", "amount": 1.0},
		"f_pad": {"layer": "far_arm", "attach": "torso", "hinge": [45, 47]},
		"n_pad": {"layer": "near_arm", "attach": "torso", "hinge": [29, 46]},
	}
	_scarf(f)
	_arm(f, "f")
	_leg(f, "f")
	_torso(f)
	_leg(f, "n")
	_head(f)
	_arm(f, "n")
	f.save("echo", LAYERS, LAYER_PARTS)


static func _scarf(f) -> void:
	var R := Figure.ramp
	# Two tails trailing from the collar, each with a fold line.
	f.part("scarf")
	f.poly([[35, 41], [30, 42], [24, 47], [16, 52], [10, 58], [13, 58], [18, 55], [15, 62], [21, 56], [27, 50],
			[33, 46]], R.call(PURPLE))
	f.stroke([[32.5, 43.6], [26, 47.6], [18.5, 52.6], [13, 57]], [0.25, 0.4, 0.4, 0.2], PURPLE[0], {"alpha": 0.75})
	f.poly([[33, 44], [27, 49], [22, 56], [20, 63], [24, 58], [29, 51]], Figure.far(R.call(PURPLE), 0.18))
	f.stroke([[31, 46.8], [26, 52], [22.4, 59]], [0.25, 0.4, 0.2], PURPLE[0], {"alpha": 0.75})


static func _arm(f, side: String) -> void:
	var R := Figure.ramp
	var far := side == "f"
	var k := func(rp: Array) -> Array: return Figure.far(R.call(rp)) if far else R.call(rp)
	var sh: Vector2 = f.J(side + "_shoulder")
	var el: Vector2 = f.J(side + "_elbow")
	var ha: Vector2 = f.J(side + "_hand")
	var d := (ha - el).normalized()
	var n := Vector2(-d.y, d.x)
	var teal: Array = k.call(TEAL)
	var purple: Array = k.call(PURPLE)
	var gun: Array = k.call(GUN)
	f.part(side + "_fore")
	# Pistol held along the forearm, barrel past the fist: slide with a pale top line,
	# grip grooves, a violet cell and the muzzle.
	var g0 := ha + d * 1.0
	f.limb(g0 - n * 1.0, g0 + d * 11.0 - n * 0.4, 5.0, 4.2, gun)
	f.stroke([g0 + d * 4.6 - n * 2.4, g0 + d * 10.6 - n * 1.6], 0.35, gun[4], {"alpha": 0.8})
	f.stroke([g0 + d * 5.0 + n * 0.2, g0 + d * 10.8 + n * 0.5], 0.35, gun[0])
	f.limb(g0 + d * 9.0, g0 + d * 14.0, 2.6, 2.6, gun.map(func(c): return c.lightened(0.15)), {"bevel": 0.5})
	f.rings(g0 + d * 9.0, g0 + d * 14.0, 2.6, 2.6, [0.45], gun[0], 0.35)
	f.dot(g0 + d * 14.4, GUN[0], 0.6)
	f.ellipse(g0 + d * 4.0 + n * 2.0, 1.2, 1.2, 0.0, purple, {"line": false, "bevel": 0.4})
	f.ellipse(el, 3.0, 3.0, 0.0, k.call(SUIT))
	# Gauntlet: teal sleeve with a seam, a pale facet, a violet wrist band, the fist.
	f.limb(el + d * 1.0, ha, 7.5, 9.0, teal)
	f.stroke([el + d * 1.6 + n * 1.5, ha - d * 3.4 + n * 2.1], 0.35, teal[0], {"alpha": 0.8})
	f.ellipse(el.lerp(ha, 0.35) - n * 1.0, 2.0, 1.3, d.angle(), k.call(PLATE), {"line": false, "bevel": 0.5})
	var bc := el.lerp(ha, 0.75)
	f.poly([bc - d * 1.2 - n * 4.4, bc - d * 1.2 + n * 4.4, bc + d * 1.2 + n * 4.8, bc + d * 1.2 - n * 4.8], purple,
			{"shade": 2.0})
	f.stroke([bc - d * 0.5 - n * 4.0, bc - d * 0.5 + n * 4.0], 0.3, purple[4])
	f.fist(ha + d * 1.6, d, 3.4, 3.2, k.call(SUIT))
	f.part(side + "_upper")
	f.limb(sh, el, 6.5, 5.5, k.call(SUIT))
	f.rings(sh, el, 6.5, 5.5, [0.5, 0.68, 0.86], (k.call(SUIT) as Array)[3], 0.3)
	# Round teal shoulder guard with a purple rim.
	f.part(side + "_pad")
	var o := sh
	if far:
		f.ellipse(o + Vector2(1, -1), 4.5, 4.0, 0.0, teal)
		f.stroke([o + Vector2(-2.6, 0.4), o + Vector2(1.2, 1.2), o + Vector2(4.6, -0.2)], 0.35, teal[0])
	else:
		f.ellipse(o + Vector2(-1, -1), 5.5, 4.8, -0.2, teal)
		f.ellipse(o + Vector2(0, -3), 3.0, 2.0, -0.2, k.call(PLATE), {"line": false, "bevel": 0.6})
		f.stroke([o + Vector2(-6.0, 0.0), o + Vector2(-1.4, 0.9), o + Vector2(3.9, -0.5)], 0.35, teal[0])
		f.poly([o + Vector2(-7, 2), o + Vector2(5, 2), o + Vector2(4, 4.5), o + Vector2(-6, 4.5)], purple)
		f.stroke([o + Vector2(-6.2, 2.8), o + Vector2(4.2, 2.8)], 0.3, purple[4])


static func _leg(f, side: String) -> void:
	var R := Figure.ramp
	var far := side == "f"
	var k := func(rp: Array) -> Array: return Figure.far(R.call(rp)) if far else R.call(rp)
	var hip: Vector2 = f.J(side + "_hip")
	var knee: Vector2 = f.J(side + "_knee")
	var ankle: Vector2 = f.J(side + "_ankle")
	var teal: Array = k.call(TEAL)
	var purple: Array = k.call(PURPLE)
	var dark: Array = k.call(DARK)
	f.part(side + "_thigh")
	var td := (knee - hip).normalized()
	var tn := Vector2(-td.y, td.x)
	if tn.x < 0.0:
		tn = -tn
	# Suit thigh with a teal plate: side seam and joint rings above the knee.
	f.limb(hip, knee, 10.0, 8.0, k.call(SUIT))
	f.rings(hip, knee, 10.0, 8.0, [0.8, 0.9], (k.call(SUIT) as Array)[3], 0.3)
	f.limb(hip + td * 3.0, hip + td * 10.0, 8.0, 6.5, teal)
	f.stroke([hip + td * 3.4 - tn * 1.2, hip + td * 10.2 - tn * 0.9], 0.35, teal[0], {"alpha": 0.8})
	f.part(side + "_boot")
	var d := (ankle - knee).normalized()
	var bn := Vector2(-d.y, d.x)
	if bn.x < 0.0:
		bn = -bn
	# Chunky teal boot: wide shin with a pale facet and a back seam, a dark knee cap
	# with a violet light, a violet ankle band, a round toe with a cap and a dark sole.
	f.limb(knee + d * 1.5, ankle, 8.0, 10.0, teal)
	f.limb(knee + d * 5.0, ankle - d * 2.0, 3.0, 3.5, k.call(PLATE), {"line": false, "spec": false, "shade": 2.0,
			"bevel": 0.5})
	f.stroke([knee + d * 4.4 - bn * 2.2, ankle - d * 1.6 - bn * 3.0], 0.35, teal[0], {"alpha": 0.8})
	f.ellipse(knee + Vector2(1, 0), 4.6, 4.0, 0.0, dark)
	f.ellipse(knee + Vector2(2, -1), 1.6, 1.6, 0.0, purple, {"bevel": 0.45, "line_w": 0.4})
	f.dot(knee + Vector2(2.5, -1.5), PURPLE[4], 0.32)
	f.limb(ankle + Vector2(-5, 0), ankle + Vector2(5, 0), 3.0, 3.0, purple)
	f.stroke([ankle + Vector2(-5.2, -0.8), ankle + Vector2(5.2, -0.8)], 0.3, purple[4])
	f.poly([ankle + Vector2(-6, 1), ankle + Vector2(5, 1), ankle + Vector2(11, 4), ankle + Vector2(12, 8),
			ankle + Vector2(-6, 8)], teal)
	f.poly([ankle + Vector2(2, 2), ankle + Vector2(7, 3), ankle + Vector2(9, 5), ankle + Vector2(3, 5)],
			k.call(PLATE), {"line": false})
	f.stroke([ankle + Vector2(8.2, 2.8), ankle + Vector2(10.0, 4.6), ankle + Vector2(9.4, 6.5)], 0.35, teal[0])
	f.stroke([ankle + Vector2(-3.0, 1.4), ankle + Vector2(-3.6, 4.0), ankle + Vector2(-3.0, 6.5)], 0.35, teal[0],
			{"alpha": 0.8})
	f.poly([ankle + Vector2(-6, 6.5), ankle + Vector2(12, 6.5), ankle + Vector2(12, 8), ankle + Vector2(-6, 8)],
			dark, {"line": false, "bevel": 0.4})
	f.stroke([ankle + Vector2(-6.4, 6.5), ankle + Vector2(11.8, 6.5)], 0.3, teal[0])
	f.stroke([ankle + Vector2(0.6, 6.7), ankle + Vector2(0.6, 8.2)], 0.3, teal[0])


static func _torso(f) -> void:
	var R := Figure.ramp
	f.part("torso")
	var nk: Vector2 = f.J("neck")
	f.limb(nk + Vector2(0, -1), nk + Vector2(0, 6), 7.0, 8.0, R.call(SUIT))
	# Suit waist with two flex lines.
	f.poly([[32, 51], [42, 51], [42, 61], [33, 61]], R.call(SUIT))
	f.stroke([[36.4, 56.9], [41.6, 56.9]], 0.3, SUIT[4], {"alpha": 0.7})
	# Compact teal vest: dark side plane, teal front, purple collar, belt, diamond core.
	f.poly([[30, 45], [37, 43], [45, 44], [47, 48], [46, 54], [41, 57], [34, 56], [30, 52]], R.call(TEAL))
	f.poly([[30, 46], [34, 45], [35, 55], [31, 53]], R.call(DARK), {"line": false})
	f.stroke([[34.2, 45.2], [35.2, 55.4]], 0.35, TEAL[0])
	f.poly([[38, 45], [44, 45], [46, 48], [44, 53], [40, 55], [38, 52]], R.call(PLATE), {"line": false, "shade": 0.75,
			"bevel": 0.7})
	f.stroke([[38.4, 51.8], [40.2, 53.9], [44.2, 52.2]], 0.3, PLATE[1])
	f.poly([[41, 46.8], [43.7, 49.5], [41, 52.2], [38.3, 49.5]], R.call(PURPLE), {"bevel": 0.5, "line_w": 0.4})
	f.dot(Vector2(41.5, 48.6), "f4ecff", 0.4)
	f.poly([[33, 39], [41, 39], [43, 43], [32, 43]], R.call(PURPLE))
	f.stroke([[33.4, 39.9], [40.8, 39.9]], 0.35, PURPLE[4])
	f.stroke([[38.0, 40.6], [38.8, 43.0]], 0.35, PURPLE[0])
	f.poly([[31, 58], [43, 58], [43, 61], [31, 61]], R.call(PURPLE))
	f.stroke([[31.5, 58.8], [34.6, 58.8]], 0.3, PURPLE[4])
	f.stroke([[39.6, 58.8], [42.6, 58.8]], 0.3, PURPLE[4])
	f.poly([[35, 57.5], [39, 57.5], [39, 61.5], [35, 61.5]], R.call(GOLD))
	f.poly([[36.2, 58.7], [37.8, 58.7], [37.8, 60.3], [36.2, 60.3]], [Color(GOLD[0]), Color(GOLD[1]), Color(GOLD[1]),
			Color(GOLD[2]), Color(GOLD[3])], {"line": false, "bevel": 0.3})
	f.poly([[39, 61], [45, 61], [44, 66], [40, 66]], R.call(TEAL))
	f.stroke([[40.0, 63.6], [44.4, 63.6]], 0.3, TEAL[0], {"alpha": 0.8})


static func _head(f) -> void:
	var R := Figure.ramp
	f.part("head")
	# Face origin: the bridge of the nose at eye height (FaceKit); everything on the
	# head is placed from it. The chin tip lands about 1 unit above head_at.
	var o: Vector2 = f.head_at + FACE_AT
	var at := func(pts: Array) -> Array: return Figure.rel(o, pts)
	var hair := {"bevel": 0.6}
	# Spiky hair swept back: broad spikes behind the hair mass first.
	for sp in [[[-7.6, -8.4], [-19.8, -12.8], [-9.6, -3.2]], [[-10.6, -5.4], [-21.8, -2.6], [-10.4, 1.2]],
			[[-11.2, -1.2], [-18.8, 5.6], [-7.4, 3.6]]]:
		f.poly(at.call(sp), Figure.far(R.call(HAIR), 0.12), hair)
	# Hair mass over the skull, darker underneath at the nape.
	f.curve(at.call([[5.0, -4.2, 1], [5.4, -6.0], [4.0, -8.6], [0.0, -10.2], [-6.0, -9.8], [-11.0, -7.2],
			[-13.4, -3.0], [-12.6, 1.0], [-10.2, 3.8, 1], [-5.0, 4.4, 1], [0.0, 0.0, 1]]), R.call(HAIR), {"shade": 0.3})
	f.shade(at.call([[-14, -0.6], [-9.0, -1.6], [-6.4, 0.0], [-5.0, 5.0], [-12, 5.0]]), HAIR[1])
	# Face under the fringe, whose shadow falls across the brow.
	var face := FACE.duplicate()
	face["shadow"] = Figure._pv(at.call([[-9, -9], [9, -9], [9, -1.6], [4.6, -1.4], [3.0, -3.4], [1.3, -0.7],
			[-0.4, -3.3], [-2.6, -1.7], [-3.6, -3.4], [-5.6, -0.4], [-9, -2.6]]))
	FaceKit.draw(f.r, o, face)
	# Teal headset: band over the crown, mic boom, angular ear cup with a violet light.
	f.poly(at.call([[-8.9, -3.0], [-8.5, -6.8], [-6.0, -10.3], [-4.6, -9.6], [-6.9, -6.4], [-7.2, -3.0]]),
			R.call(TEAL), {"bevel": 0.5})
	f.limb(o + Vector2(-7.2, 2.2), o + Vector2(-2.9, 4.5), 0.9, 0.8, R.call(DARK), {"bevel": 0.3})
	f.ellipse(o + Vector2(-2.6, 4.6), 0.8, 0.65, 0.4, R.call(PURPLE), {"bevel": 0.3, "line_w": 0.3})
	f.poly(at.call([[-10.4, -3.0], [-7.2, -3.5], [-5.8, -1.4], [-6.0, 1.9], [-7.8, 3.3], [-10.4, 2.6], [-11.4, 0.0]]),
			R.call(TEAL))
	f.poly(at.call([[-9.8, -2.0], [-7.6, -2.4], [-6.9, -0.9], [-9.6, -0.5]]), R.call(PLATE), {"line": false, "bevel": 0.4})
	f.stroke(at.call([[-9.8, 1.1], [-7.2, 0.7]]), 0.7, PURPLE[0])
	f.stroke(at.call([[-9.6, 1.05], [-7.4, 0.72]]), 0.4, PURPLE[3])
	# Fringe: jagged locks over the brow, and a sideburn in front of the ear cup.
	f.poly(at.call([[-6.9, -4.2], [-5.5, -3.8], [-5.3, 0.8], [-6.0, 3.5], [-6.9, 1.0]]), R.call(HAIR), {"bevel": 0.5})
	f.poly(at.call([[-7.3, -6.8], [5.3, -6.6], [5.2, -4.2], [4.6, -2.2], [3.0, -4.4], [1.3, -1.5], [-0.4, -4.3],
			[-2.6, -2.5], [-3.6, -4.4], [-5.6, -1.2], [-7.0, -3.6]]), R.call(HAIR), {"bevel": 0.6, "shade": 2.0})
	# Side spike, then the goggle strap around the skull, then the top spikes over it.
	f.poly(at.call([[-10.2, -7.4], [-19.4, -12.4], [-4.2, -4.8]]), R.call(HAIR), hair)
	f.poly(at.call([[-1.8, -8.8], [-6.2, -8.2], [-10.5, -6.6], [-13.5, -4.1], [-12.6, -3.0], [-9.5, -5.2],
			[-5.8, -6.7], [-1.8, -7.2]]), R.call(GOLD), {"bevel": 0.45})
	for sp in [[[-6.2, -8.8], [-13.4, -19.2], [0.8, -7.6]], [[-1.2, -8.4], [2.8, -16.2], [3.8, -5.8]]]:
		f.poly(at.call(sp), R.call(HAIR), hair)
	# Gold goggles pushed up over the hair: two lenses with violet glass.
	f.limb(o + Vector2(1.6, -6.9), o + Vector2(2.6, -6.6), 1.1, 1.1, R.call(GOLD), {"bevel": 0.4})
	f.ellipse(o + Vector2(-0.4, -7.0), 2.7, 2.2, -0.15, R.call(GOLD), {"bevel": 0.6})
	f.ellipse(o + Vector2(-0.4, -7.0), 1.8, 1.35, -0.15, R.call(PURPLE), {"bevel": 0.4, "line_w": 0.35})
	f.ellipse(o + Vector2(3.6, -6.3), 1.7, 2.0, 0.0, R.call(GOLD), {"bevel": 0.6})
	f.ellipse(o + Vector2(3.6, -6.3), 1.0, 1.25, 0.0, R.call(PURPLE), {"bevel": 0.4, "line_w": 0.35})
	f.stroke([o + Vector2(-1.3, -7.5), o + Vector2(0.1, -7.75)], 0.35, "ffffff")
	f.stroke([o + Vector2(3.3, -6.9), o + Vector2(3.9, -7.0)], 0.3, "ffffff")
