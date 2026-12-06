extends RefCounted
## SABLE in high resolution (phase 17; the shapes of the phase 15 remodel): a tall,
## slim swordsman in steel-blue plate with white highlights over a dark navy suit,
## orange trim, a high collar and chest strap, swept angular pauldrons, pointed knee
## guards and boots, a long three-tail coat and a saber across the back. The head is a
## three-quarter view with a face in the style of the 32-bit era hero art (FaceKit):
## sleek steel helmet swept back to a point, an orange V rim with a small cyan gem over
## the nose, an orange blade crest swept back, silver bangs and sideburn and a long
## silver ponytail (its own part).
## Coordinates are design units (2 per world unit); figure.gd renders them at density 6.

const Figure = preload("res://tools/sprites/figures/figure.gd")
const FaceKit = preload("res://tools/sprites/figures/face_kit.gd")

const LAYERS := ["back", "far_arm", "far_leg", "body", "near_leg", "head", "near_arm"]
const LAYER_PARTS := {"back": ["ponytail", "coat", "sheath"], "far_arm": ["f_fore", "f_upper", "f_pad"],
		"far_leg": ["f_thigh", "f_boot"], "body": ["torso"], "near_leg": ["n_thigh", "n_boot"],
		"head": ["head"], "near_arm": ["n_fore", "n_upper", "n_pad"]}

const STEEL := ["141a36", "36407a", "5a68a8", "93a2da", "e2e8fa"]
const PLATE := ["141a36", "7a88c0", "c4cdee", "eef1fc", "ffffff"]
const DARK := ["0c1024", "1e2448", "2e3664", "4a5490", "7482c0"]
const SUIT := ["0b0f20", "151a32", "1f2440", "2e3560", "46508a"]
const ORANGE := ["4a1e08", "a8501c", "f08a3a", "ffc28a", "fff0dc"]
const CYAN := ["0c3a48", "1d8fa0", "3de0ee", "b8f8ff", "ffffff"]
const COAT := ["10142a", "2c3360", "3e4778", "5a669e", "8a96c8"]
const HAIR := ["3a4060", "9aa3c4", "c9d0e6", "eef2ff", "ffffff"]

## The face (FaceKit): where its origin (bridge of the nose at eye height) sits from
## head_at, and its colours.
const FACE_AT := Vector2(0.2, -6.9)
const FACE := {"scale": 1.2, "iris": ["0c3a48", "1d8fa0", "3de0ee"]}


static func build() -> void:
	var f := Figure.new(76, 108, 106)
	f.outline = Color("0b0f20")
	f.joints = {
		"neck": Vector2(40, 41), "head": Vector2(41, 30), "pelvis": Vector2(38, 62),
		"n_shoulder": Vector2(31, 47), "n_elbow": Vector2(28, 57), "n_hand": Vector2(27, 67),
		"f_shoulder": Vector2(48, 48), "f_elbow": Vector2(51, 57), "f_hand": Vector2(53, 66),
		"n_hip": Vector2(34, 64), "n_knee": Vector2(30, 81), "n_ankle": Vector2(27, 97),
		"f_hip": Vector2(42, 64), "f_knee": Vector2(46, 81), "f_ankle": Vector2(48, 97),
	}
	f.head_at = Vector2(40, 40)
	f.accessories = {
		"ponytail": {"layer": "back", "attach": "head", "hinge": [33, 24], "move": "flow", "amount": 0.7},
		"coat": {"layer": "back", "attach": "torso", "hinge": [34, 62], "move": "flow", "amount": 0.9},
		"sheath": {"layer": "back", "attach": "torso", "hinge": [33, 49]},
		"f_pad": {"layer": "far_arm", "attach": "torso", "hinge": [48, 48]},
		"n_pad": {"layer": "near_arm", "attach": "torso", "hinge": [31, 47]},
	}
	_back(f)
	_arm(f, "f")
	_leg(f, "f")
	_torso(f)
	_leg(f, "n")
	_head(f)
	_arm(f, "n")
	f.save("sable", LAYERS, LAYER_PARTS)


static func _back(f) -> void:
	var R := Figure.ramp
	# Long jagged silver ponytail from the back of the helmet to the waist: a shaded
	# under-lock, strand lines and an orange tie near the root.
	f.part("ponytail")
	f.poly([[33, 20], [28, 22], [24, 28], [22, 36], [19, 44], [21, 43], [18, 52], [22, 47], [21, 58],
			[25, 49], [26, 42], [29, 34], [32, 27], [35, 24]], R.call(HAIR), {"shade": 0.55})
	f.shade([[29, 25], [26, 31], [24, 39], [22.5, 47], [26, 40], [28, 32]], HAIR[1])
	f.stroke([[31.5, 24.5], [27.5, 30], [25.2, 38], [23.4, 45.5]], [0.3, 0.45, 0.4, 0.2], HAIR[0], {"alpha": 0.7})
	f.stroke([[25.5, 27.5], [23.3, 35], [21.4, 42.5]], [0.2, 0.4, 0.2], HAIR[4])
	f.stroke([[23.6, 47.5], [22.3, 52], [21.6, 55.5]], [0.3, 0.3, 0.15], HAIR[0], {"alpha": 0.6})
	f.poly([[23.0, 30.6], [29.9, 33.0], [29.0, 35.4], [22.2, 33.0]], R.call(ORANGE), {"shade": 2.0})
	f.stroke([[23.4, 31.5], [29.2, 33.5]], 0.35, ORANGE[4])
	# Coat: three tails from the back of the belt, each with a fold and a pale edge,
	# the front one with an orange hem.
	f.part("coat")
	f.poly([[23, 62], [30, 61], [27, 75], [22, 89], [18, 91], [19, 77]], Figure.far(R.call(COAT), 0.15))
	f.stroke([[26.5, 63], [23.6, 76], [20.4, 89]], [0.3, 0.4, 0.2], COAT[0])
	f.poly([[29, 61], [35, 61], [33, 75], [29, 93], [24, 96], [25, 79]], R.call(COAT))
	f.shade([[29, 61], [31.5, 61], [29, 78], [26, 94], [24, 96], [25, 79]], COAT[1])
	f.stroke([[31.6, 62], [29.2, 78], [26.4, 93]], [0.3, 0.4, 0.2], COAT[0])
	f.poly([[33, 61], [38, 61], [37, 73], [34, 89], [31, 85], [32, 73]], R.call(COAT))
	f.stroke([[35.6, 62], [35, 74], [33.2, 86]], [0.3, 0.4, 0.2], COAT[0])
	f.poly([[25, 87], [29, 91], [29, 93], [24, 96], [24, 92]], R.call(ORANGE), {"line": false, "shade": 2.0})
	f.stroke([[24.6, 90], [28.6, 92.4]], 0.3, ORANGE[0])
	# Saber across the back: hilt over the near shoulder, sheath past the hip.
	f.part("sheath")
	var top := Vector2(37, 37)
	var bottom := Vector2(23, 69)
	var up := (top - bottom).normalized()
	var across := Vector2(-up.y, up.x)
	f.limb(bottom, top, 4.2, 4.6, R.call(DARK))
	f.stroke([bottom + up * 4.0 + across * 0.9, top - up * 2.0 + across * 1.0], 0.4, DARK[4], {"alpha": 0.7})
	f.rings(bottom, top, 4.2, 4.6, [0.3, 0.62], DARK[0], 0.4)
	f.limb(bottom - up * 0.5, bottom + up * 3.0, 4.8, 4.8, R.call(ORANGE))
	f.limb(top - up * 1.0, top + up * 1.5, 7.0, 7.0, R.call(ORANGE))
	f.limb(top + up * 1.5, top + up * 8.0, 3.0, 3.0, R.call(SUIT))
	f.rings(top + up * 1.5, top + up * 8.0, 3.0, 3.0, [0.3, 0.5, 0.7], SUIT[3], 0.35)
	f.ellipse(top + up * 9.0, 2.0, 2.0, 0.0, R.call(ORANGE))


static func _arm(f, side: String) -> void:
	var R := Figure.ramp
	var far := side == "f"
	var k := func(rp: Array) -> Array: return Figure.far(R.call(rp)) if far else R.call(rp)
	var sh: Vector2 = f.J(side + "_shoulder")
	var el: Vector2 = f.J(side + "_elbow")
	var ha: Vector2 = f.J(side + "_hand")
	f.part(side + "_fore")
	var d := (ha - el).normalized()
	var n := Vector2(-d.y, d.x)
	if n.x < 0.0:
		n = -n  # towards the front
	var steel: Array = k.call(STEEL)
	var orange: Array = k.call(ORANGE)
	f.ellipse(el, 3.2, 3.2, 0.0, k.call(SUIT))
	# Gauntlet: flared steel sleeve with a seam down the back, a white facet, an
	# orange wrist band with a pale edge, and the fist.
	f.limb(el + d * 1.0, ha, 7.5, 9.5, steel)
	f.stroke([el + d * 1.6 - n * 1.5, ha - d * 3.6 - n * 2.2], 0.35, steel[0], {"alpha": 0.8})
	f.ellipse(el.lerp(ha, 0.33) + n * 1.2, 2.2, 1.2, d.angle(), k.call(PLATE), {"line": false, "bevel": 0.5})
	var bc := el.lerp(ha, 0.72)
	f.poly([bc - d * 1.3 - n * 4.7, bc - d * 1.3 + n * 4.7, bc + d * 1.3 + n * 5.1, bc + d * 1.3 - n * 5.1], orange,
			{"shade": 2.0})
	f.stroke([bc - d * 0.55 - n * 4.2, bc - d * 0.55 + n * 4.2], 0.3, orange[4])
	f.fist(ha + d * 2.4, d, 3.8, 3.4, k.call(DARK))
	f.part(side + "_upper")
	f.limb(sh, el, 6.5, 5.5, k.call(SUIT))
	f.rings(sh, el, 6.5, 5.5, [0.5, 0.68, 0.86], (k.call(SUIT) as Array)[3], 0.3)
	# Swept angular pauldron with a thick orange lower edge (its own part: it stays on
	# the shoulder while the arm swings the saber).
	f.part(side + "_pad")
	var o := sh
	if far:
		f.poly([o + Vector2(-4, -5), o + Vector2(3, -6), o + Vector2(6, -2), o + Vector2(4, 3), o + Vector2(-3, 3)],
				steel)
		f.stroke([o + Vector2(-2.6, -2.4), o + Vector2(2.6, -3.2), o + Vector2(4.4, -0.8)], 0.35, steel[0])
		f.poly([o + Vector2(-3, 2), o + Vector2(4, 2), o + Vector2(4, 4), o + Vector2(-3, 4)], orange)
	else:
		f.poly([o + Vector2(-9, -3), o + Vector2(-2, -6), o + Vector2(5, -4), o + Vector2(6, 2), o + Vector2(0, 6),
				o + Vector2(-8, 4)], steel)
		f.poly([o + Vector2(-5, -3), o + Vector2(0, -5), o + Vector2(4, -3), o + Vector2(-1, -1)], k.call(PLATE),
				{"line": false})
		# Panel seam under the white facet and a rivet at the back.
		f.stroke([o + Vector2(-7.4, -0.4), o + Vector2(-0.6, 1.4), o + Vector2(4.6, -1.0)], 0.35, steel[0])
		f.dot(o + Vector2(-6.2, 1.6), STEEL[0], 0.45)
		f.dot(o + Vector2(-6.3, 1.5), STEEL[3], 0.22)
		f.poly([o + Vector2(-8, 3), o + Vector2(0, 5), o + Vector2(6, 1), o + Vector2(6, 3), o + Vector2(0, 7),
				o + Vector2(-8, 5)], orange)
		f.stroke([o + Vector2(-7.4, 3.7), o + Vector2(0, 5.6), o + Vector2(5.4, 2.0)], 0.3, orange[4])
		f.poly([o + Vector2(-12, -4), o + Vector2(-8, -4), o + Vector2(-9, -1)], orange)


static func _leg(f, side: String) -> void:
	var R := Figure.ramp
	var far := side == "f"
	var k := func(rp: Array) -> Array: return Figure.far(R.call(rp)) if far else R.call(rp)
	var hip: Vector2 = f.J(side + "_hip")
	var knee: Vector2 = f.J(side + "_knee")
	var ankle: Vector2 = f.J(side + "_ankle")
	var steel: Array = k.call(STEEL)
	var orange: Array = k.call(ORANGE)
	var dark: Array = k.call(DARK)
	f.part(side + "_thigh")
	var td := (knee - hip).normalized()
	var tn := Vector2(-td.y, td.x)
	if tn.x < 0.0:
		tn = -tn
	# Suit thigh with a dark armour plate: pale front edge, side seam, joint rings.
	f.limb(hip, knee, 10.0, 8.0, k.call(SUIT))
	f.rings(hip, knee, 10.0, 8.0, [0.82, 0.92], (k.call(SUIT) as Array)[3], 0.3)
	f.limb(hip + td * 4.0, hip + td * 12.0, 7.0, 5.5, dark, {"shade": 0.2})
	f.stroke([hip + td * 4.6 + tn * 1.9, hip + td * 11.6 + tn * 1.5], 0.4, dark[4], {"alpha": 0.75})
	f.stroke([hip + td * 4.4 - tn * 0.9, hip + td * 12.2 - tn * 0.6], 0.35, dark[0])
	f.part(side + "_boot")
	var d := (ankle - knee).normalized()
	var bn := Vector2(-d.y, d.x)
	if bn.x < 0.0:
		bn = -bn
	# Shin: steel greave with a white facet down the front and a seam at the back.
	f.limb(knee + d * 2.0, ankle, 8.5, 6.5, steel)
	f.limb(knee + d * 6.0, ankle - d * 4.0, 3.0, 2.0, k.call(PLATE), {"line": false, "spec": false, "shade": 2.0,
			"bevel": 0.5})
	f.stroke([knee + d * 4.0 - bn * 2.2, ankle - d * 3.0 - bn * 1.7], 0.35, steel[0], {"alpha": 0.8})
	# Pointed knee guard with an orange gem.
	f.poly([knee + Vector2(-4, -4), knee + Vector2(2, -6), knee + Vector2(6, -2), knee + Vector2(4, 3),
			knee + Vector2(-3, 3)], steel)
	f.poly([knee + Vector2(-1, -4), knee + Vector2(2, -5), knee + Vector2(4, -2), knee + Vector2(1, -1)],
			k.call(PLATE), {"line": false})
	f.ellipse(knee + Vector2(1.5, 0.2), 1.5, 1.5, 0.0, orange, {"bevel": 0.45, "line_w": 0.4})
	f.dot(knee + Vector2(1.9, -0.3), ORANGE[4], 0.3)
	# Long pointed boot: orange cuff with a pale edge, steel foot sweeping to a point
	# with a toe cap and an instep facet, dark sole with a heel.
	f.limb(ankle + Vector2(-4, -2), ankle + Vector2(4, -2), 3.5, 3.5, orange)
	f.stroke([ankle + Vector2(-4.4, -3.0), ankle + Vector2(4.4, -3.0)], 0.3, orange[4])
	f.poly([ankle + Vector2(-5, -1), ankle + Vector2(4, -1), ankle + Vector2(9, 3), ankle + Vector2(16, 7),
			ankle + Vector2(16, 8.5), ankle + Vector2(-5, 8.5), ankle + Vector2(-6, 4)], steel)
	f.poly([ankle + Vector2(1, 0), ankle + Vector2(5, 1), ankle + Vector2(9, 4), ankle + Vector2(4, 4)],
			k.call(PLATE), {"line": false})
	f.stroke([ankle + Vector2(9.6, 3.9), ankle + Vector2(8.2, 7.0)], 0.35, steel[0])
	f.stroke([ankle + Vector2(-2.6, -0.4), ankle + Vector2(-3.4, 3.4), ankle + Vector2(-2.4, 7.0)], 0.35, steel[0],
			{"alpha": 0.8})
	f.poly([ankle + Vector2(-5, 7), ankle + Vector2(16, 7), ankle + Vector2(16, 8.5), ankle + Vector2(-5, 8.5)],
			dark, {"line": false, "bevel": 0.4})
	f.stroke([ankle + Vector2(-5.4, 7.0), ankle + Vector2(15.6, 7.0)], 0.3, steel[0])
	f.stroke([ankle + Vector2(1.6, 7.2), ankle + Vector2(1.6, 8.6)], 0.3, steel[0])


static func _torso(f) -> void:
	var R := Figure.ramp
	f.part("torso")
	var nk: Vector2 = f.J("neck")
	f.limb(nk + Vector2(0, -1), nk + Vector2(0, 8), 7.0, 8.0, R.call(SUIT))
	# Narrow waist with segmented dark plates.
	f.poly([[34, 53], [45, 53], [44, 62], [35, 62]], R.call(SUIT))
	for i in 3:
		var y := 53.5 + i * 2.6
		f.poly([[38, y], [44, y], [44, y + 1.8], [38, y + 1.8]], R.call(DARK), {"line": false, "spec": false,
				"bevel": 0.45})
	# Chest: dark side plane at the back, steel front, white plate over the chest
	# with a cyan core.
	f.poly([[32, 46], [39, 44], [47, 45], [50, 49], [48, 54], [42, 57], [36, 56], [32, 52]], R.call(STEEL))
	f.poly([[32, 47], [36, 46], [37, 55], [33, 53]], R.call(DARK), {"line": false})
	f.stroke([[36.2, 46.2], [37.2, 55.4]], 0.35, STEEL[0])
	f.poly([[40, 46], [46, 46], [49, 49], [47, 53], [42, 55], [40, 53]], R.call(PLATE))
	f.stroke([[40.6, 52.2], [42.4, 53.8], [46.4, 52.2]], 0.3, PLATE[1])
	f.ellipse(Vector2(44, 50), 2.0, 1.7, 0.0, R.call(CYAN), {"bevel": 0.5, "line_w": 0.4})
	f.dot(Vector2(44.6, 49.4), "ffffff", 0.35)
	# High orange collar (dark opening, pale top edge) and a diagonal chest strap.
	f.poly([[35, 41], [44, 41], [46, 45], [35, 45]], R.call(ORANGE))
	f.stroke([[35.6, 41.9], [43.6, 41.9]], 0.35, ORANGE[4])
	f.stroke([[40.2, 42.6], [41.2, 45.0]], 0.35, ORANGE[0])
	f.limb(Vector2(47, 46), Vector2(34, 59), 2.4, 2.4, R.call(ORANGE), {"shade": 2.0})
	f.poly([[39.3, 51.6], [41.5, 51.6], [41.5, 53.9], [39.3, 53.9]], R.call(STEEL), {"bevel": 0.4, "line_w": 0.35})
	# Belt with a steel buckle and cyan gem; hip plates with a seam.
	f.poly([[32, 60], [46, 60], [46, 63], [32, 63]], R.call(ORANGE))
	f.stroke([[32.5, 60.8], [36.5, 60.8]], 0.3, ORANGE[4])
	f.stroke([[42.5, 60.8], [45.5, 60.8]], 0.3, ORANGE[4])
	f.poly([[37, 59], [42, 59], [42, 64], [37, 64]], R.call(STEEL))
	f.poly([[38.5, 60.6], [40.5, 60.6], [40.5, 62.4], [38.5, 62.4]],
			[Color(CYAN[0]), Color(CYAN[1]), Color(CYAN[2]), Color(CYAN[3]), Color(CYAN[4])],
			{"bevel": 0.3, "line_w": 0.3})
	f.dot(Vector2(40.0, 61.1), "ffffff", 0.25)
	f.poly([[41, 63], [48, 63], [47, 69], [42, 69]], R.call(STEEL))
	f.stroke([[42.2, 66.4], [47.2, 66.4]], 0.3, STEEL[0], {"alpha": 0.8})
	f.poly([[30, 63], [36, 63], [35, 68], [31, 67]], Figure.far(R.call(STEEL), 0.12))


static func _head(f) -> void:
	var R := Figure.ramp
	f.part("head")
	# Face origin: the bridge of the nose at eye height (FaceKit); everything on the
	# head is placed from it. The chin tip lands about 1 unit above head_at.
	var o: Vector2 = f.head_at + FACE_AT
	var at := func(pts: Array) -> Array: return Figure.rel(o, pts)
	# Helmet shell: a sleek steel shape swept back to a point, a darker nape under a
	# seam, a sheen along the crown.
	f.curve(at.call([[5.3, -4.0, 1], [5.8, -5.9], [4.9, -8.2, 1], [0.4, -10.3], [-5.8, -10.0, 1], [-11.4, -7.2],
			[-15.0, -2.4, 1], [-11.6, -0.2], [-10.4, 3.6, 1], [-4.5, 4.2, 1], [0.0, 0.0, 1]]), R.call(STEEL),
			{"shade": 0.3})
	f.shade(at.call([[-7.4, -5.8], [-10.6, -4.7], [-15.4, -2.6], [-12, 0], [-10.4, 4.5], [-6.0, 4.5]]), DARK[2])
	f.stroke(at.call([[-7.4, -5.8], [-10.6, -4.7], [-14.6, -2.7]]), 0.4, STEEL[0])
	f.shade(at.call([[-5.2, -8.9], [-9.4, -7.6], [-12.4, -5.6], [-9.2, -6.6]]), STEEL[4], {"alpha": 0.8})
	f.stroke(at.call([[-5.9, -9.9], [-7.6, -5.9]]), 0.35, STEEL[0], {"alpha": 0.85})
	# Face in the opening under the V rim; the rim's shadow falls across the brow.
	var face := FACE.duplicate()
	face["window"] = Figure._pv(at.call([[-9, -5.2], [1.0, -3.4], [7, -4.9], [9, 9], [-9, 9]]))
	face["shadow"] = Figure._pv(at.call([[-9, -9], [9, -9], [9, -2.9], [5.6, -2.9], [1.0, -1.0], [-7.3, -3.0],
			[-9, -3.1]]))
	FaceKit.draw(f.r, o, face)
	# Angular cheek plate over the ear side of the face, with a slatted orange vent.
	f.poly(at.call([[-6.9, -4.8], [-5.5, 0.5], [-3.3, 4.0], [-5.4, 4.9], [-9.6, 4.4], [-11.1, 1.2], [-10.4, -3.2]]),
			R.call(STEEL), {"shade": 0.5})
	f.poly(at.call([[-10.0, -2.1], [-7.0, -2.6], [-6.4, 1.3], [-9.4, 1.9]]), R.call(ORANGE), {"bevel": 0.6})
	f.stroke(at.call([[-9.3, -0.9], [-7.3, -1.2]]), 0.45, ORANGE[0])
	f.stroke(at.call([[-9.1, 0.5], [-7.1, 0.2]]), 0.45, ORANGE[0])
	# Silver sideburn in front of the plate and a swept lock of the bangs.
	f.poly(at.call([[-6.9, -4.3], [-5.5, -4.0], [-5.2, 0.4], [-5.9, 3.3], [-6.6, 0.8]]), R.call(HAIR), {"bevel": 0.5})
	f.poly(at.call([[-6.3, -4.5], [-3.2, -3.9], [-4.2, -2.4], [-4.9, -0.7], [-5.5, -2.5]]), R.call(HAIR),
			{"bevel": 0.5})
	f.poly(at.call([[3.2, -3.6], [4.9, -4.1], [4.3, -2.3]]), R.call(HAIR), {"bevel": 0.5})
	# Orange V rim with a small cyan gem over the nose.
	f.poly(at.call([[-7.3, -4.5], [1.0, -2.6], [5.6, -4.2], [5.9, -6.0], [1.0, -4.7], [-7.5, -6.4]]), R.call(ORANGE),
			{"line_w": 0.45})
	# Blade crest from the rim, swept back (a V fin seen in three-quarter view).
	f.poly(at.call([[0.9, -4.6], [-0.2, -8.4], [-10.2, -16.8], [-4.4, -8.8], [-1.9, -5.1]]), R.call(ORANGE))
	f.poly(at.call([[1.2, -4.6], [3.2, -5.0], [5.3, -10.9], [2.9, -7.8]]), R.call(ORANGE))
	f.poly(at.call([[1.0, -4.95], [1.95, -3.65], [1.0, -2.35], [0.05, -3.65]]),
			[Color(CYAN[0]), Color(CYAN[2]), Color(CYAN[2]), Color(CYAN[3]), Color(CYAN[4])],
			{"bevel": 0.35, "line_w": 0.35})
	f.dot(o + Vector2(1.2, -3.95), "ffffff", 0.25)
