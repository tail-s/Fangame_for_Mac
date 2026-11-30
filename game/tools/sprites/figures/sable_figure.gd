extends RefCounted
## SABLE at 2x (phase 15 remodel): a tall, slim swordsman in steel-blue plate with
## white highlights over a dark navy suit, orange trim, a high collar and chest strap,
## swept angular pauldrons, pointed knee guards and boots, a long three-tail coat, a
## saber across the back, and a side-view head like IX's: sleek steel helmet with an
## orange V rim and blade crest, silver bangs and a long silver ponytail.

const Figure = preload("res://tools/sprites/figures/figure.gd")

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

## Side-view head, facing right; the grid cell HEAD_NECK sits on the head_at point.
const HEAD_NECK := Vector2i(16, 23)
const HEAD := [
	".......................",
	".......................",
	".......................",
	".......................",
	".......................",
	".......................",
	".......................",
	".......KKKKKKK.........",
	".....KK5566666KK.......",
	"....K345556666666K.....",
	"...K23445555566666K....",
	"..K1233445555556665K...",
	"..K12233444555555qqsK..",
	".K112233444455qqqscbK..",
	".K1122ppqqqqqqbcccbcK..",
	".K11pqsqp1ab3cbfsEEEK..",
	".K11qspsq1abcbfFoIEhK..",
	".K11pqsqp1abbfFFfJJhhK.",
	".K112ppp11abbfFFFFFFfK.",
	".K11122211abcsfFFFFFK..",
	"..K1111111aab2fFFnnFK..",
	"...KKKKKKKKab1sfFFFFK..",
	"...........KKKKsffFK...",
	"...............KKKK....",
	".......................",
]
const HEAD_PAL := {"K": "0b0f20", "1": "1e2448", "2": "2e3664", "3": "45518e", "4": "5a68a8", "5": "93a2da",
		"6": "d6def8", "p": "a8501c", "q": "f08a3a", "s": "ffc28a", "D": "3de0ee",
		"a": "8a93b8", "b": "c9d0e6", "c": "eef2ff",
		"n": "9a6650", "f": "c48a6a", "F": "e8b48c", "h": "ffd8b8",
		"E": "141428", "I": "3de0ee", "J": "1a7f9a", "o": "ffffff"}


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
	# Long jagged silver ponytail from the back of the helmet to the waist.
	f.part("ponytail")
	f.poly([[33, 20], [28, 22], [24, 28], [22, 36], [19, 44], [21, 43], [18, 52], [22, 47], [21, 58],
			[25, 49], [26, 42], [29, 34], [32, 27], [35, 24]], R.call(HAIR))
	f.poly([[29, 25], [26, 31], [24, 39], [23, 46], [26, 40], [28, 32]], R.call(HAIR).map(func(c): return c.darkened(0.25)),
			{"line": false})
	f.poly([[28, 30], [33, 23], [34, 26], [30, 31]], R.call(ORANGE), {"line": false})
	# Coat: three tails from the back of the belt, the front one with an orange hem.
	f.part("coat")
	f.poly([[23, 62], [30, 61], [27, 75], [22, 89], [18, 91], [19, 77]], Figure.far(R.call(COAT), 0.15))
	f.poly([[29, 61], [35, 61], [33, 75], [29, 93], [24, 96], [25, 79]], R.call(COAT))
	f.poly([[33, 61], [38, 61], [37, 73], [34, 89], [31, 85], [32, 73]], R.call(COAT))
	f.poly([[25, 87], [29, 91], [29, 93], [24, 96], [24, 92]], R.call(ORANGE), {"line": false})
	# Saber across the back: hilt over the near shoulder, sheath past the hip.
	f.part("sheath")
	var top := Vector2(37, 37)
	var bottom := Vector2(23, 69)
	var up := (top - bottom).normalized()
	f.limb(bottom, top, 4.2, 4.6, R.call(DARK))
	f.limb(bottom - up * 0.5, bottom + up * 3.0, 4.8, 4.8, R.call(ORANGE))
	f.limb(top - up * 1.0, top + up * 1.5, 7.0, 7.0, R.call(ORANGE))
	f.limb(top + up * 1.5, top + up * 8.0, 3.0, 3.0, R.call(SUIT))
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
	f.ellipse(el, 3.2, 3.2, 0.0, k.call(SUIT))
	f.limb(el + d * 1.0, ha, 7.5, 9.5, k.call(STEEL))
	f.limb(el.lerp(ha, 0.72) - d * 0.8, el.lerp(ha, 0.72) + d * 0.8, 9.6, 9.6, k.call(ORANGE), {"shade": 2.0})
	f.ellipse(el.lerp(ha, 0.35), 2.0, 1.4, d.angle(), k.call(PLATE), {"line": false})
	f.ellipse(ha + d * 2.4, 3.8, 3.4, d.angle(), k.call(DARK))
	f.part(side + "_upper")
	f.limb(sh, el, 6.5, 5.5, k.call(SUIT))
	# Swept angular pauldron with a thick orange lower edge (its own part: it stays on
	# the shoulder while the arm swings the saber).
	f.part(side + "_pad")
	var o := sh
	if far:
		f.poly([o + Vector2(-4, -5), o + Vector2(3, -6), o + Vector2(6, -2), o + Vector2(4, 3), o + Vector2(-3, 3)],
				k.call(STEEL))
		f.poly([o + Vector2(-3, 2), o + Vector2(4, 2), o + Vector2(4, 4), o + Vector2(-3, 4)], k.call(ORANGE))
	else:
		f.poly([o + Vector2(-9, -3), o + Vector2(-2, -6), o + Vector2(5, -4), o + Vector2(6, 2), o + Vector2(0, 6),
				o + Vector2(-8, 4)], k.call(STEEL))
		f.poly([o + Vector2(-5, -3), o + Vector2(0, -5), o + Vector2(4, -3), o + Vector2(-1, -1)], k.call(PLATE),
				{"line": false})
		f.poly([o + Vector2(-8, 3), o + Vector2(0, 5), o + Vector2(6, 1), o + Vector2(6, 3), o + Vector2(0, 7),
				o + Vector2(-8, 5)], k.call(ORANGE))
		f.poly([o + Vector2(-12, -4), o + Vector2(-8, -4), o + Vector2(-9, -1)], k.call(ORANGE))


static func _leg(f, side: String) -> void:
	var R := Figure.ramp
	var far := side == "f"
	var k := func(rp: Array) -> Array: return Figure.far(R.call(rp)) if far else R.call(rp)
	var hip: Vector2 = f.J(side + "_hip")
	var knee: Vector2 = f.J(side + "_knee")
	var ankle: Vector2 = f.J(side + "_ankle")
	f.part(side + "_thigh")
	f.limb(hip, knee, 10.0, 8.0, k.call(SUIT))
	var td := (knee - hip).normalized()
	f.limb(hip + td * 4.0, hip + td * 12.0, 7.0, 5.5, k.call(DARK), {"shade": 0.2})
	f.part(side + "_boot")
	var d := (ankle - knee).normalized()
	f.limb(knee + d * 2.0, ankle, 8.5, 6.5, k.call(STEEL))
	f.limb(knee + d * 6.0, ankle - d * 4.0, 3.0, 2.0, k.call(PLATE), {"line": false, "spec": false})
	# Pointed knee guard with an orange gem.
	f.poly([knee + Vector2(-4, -4), knee + Vector2(2, -6), knee + Vector2(6, -2), knee + Vector2(4, 3),
			knee + Vector2(-3, 3)], k.call(STEEL))
	f.poly([knee + Vector2(-1, -4), knee + Vector2(2, -5), knee + Vector2(4, -2), knee + Vector2(1, -1)],
			k.call(PLATE), {"line": false})
	f.ellipse(knee + Vector2(1.5, 0), 1.4, 1.4, 0.0, k.call(ORANGE))
	# Long pointed boot: orange cuff, steel foot sweeping to a point, dark sole.
	f.limb(ankle + Vector2(-4, -2), ankle + Vector2(4, -2), 3.5, 3.5, k.call(ORANGE))
	f.poly([ankle + Vector2(-5, -1), ankle + Vector2(4, -1), ankle + Vector2(9, 3), ankle + Vector2(16, 7),
			ankle + Vector2(16, 8.5), ankle + Vector2(-5, 8.5), ankle + Vector2(-6, 4)], k.call(STEEL))
	f.poly([ankle + Vector2(1, 0), ankle + Vector2(5, 1), ankle + Vector2(9, 4), ankle + Vector2(4, 4)],
			k.call(PLATE), {"line": false})
	f.poly([ankle + Vector2(-5, 7), ankle + Vector2(16, 7), ankle + Vector2(16, 8.5), ankle + Vector2(-5, 8.5)],
			k.call(DARK), {"line": false})


static func _torso(f) -> void:
	var R := Figure.ramp
	f.part("torso")
	var nk: Vector2 = f.J("neck")
	f.limb(nk + Vector2(0, -1), nk + Vector2(0, 8), 7.0, 8.0, R.call(SUIT))
	# Narrow waist with segmented dark plates.
	f.poly([[34, 53], [45, 53], [44, 62], [35, 62]], R.call(SUIT))
	for i in 3:
		var y := 53.5 + i * 2.6
		f.poly([[38, y], [44, y], [44, y + 1.8], [38, y + 1.8]], R.call(DARK), {"line": false, "spec": false})
	# Chest: dark side plane at the back, steel front, white plate over the chest.
	f.poly([[32, 46], [39, 44], [47, 45], [50, 49], [48, 54], [42, 57], [36, 56], [32, 52]], R.call(STEEL))
	f.poly([[32, 47], [36, 46], [37, 55], [33, 53]], R.call(DARK), {"line": false})
	f.poly([[40, 46], [46, 46], [49, 49], [47, 53], [42, 55], [40, 53]], R.call(PLATE))
	f.ellipse(Vector2(44, 50), 2.0, 1.7, 0.0, R.call(CYAN))
	# High orange collar and a diagonal chest strap.
	f.poly([[35, 41], [44, 41], [46, 45], [35, 45]], R.call(ORANGE))
	f.limb(Vector2(47, 46), Vector2(34, 59), 2.4, 2.4, R.call(ORANGE), {"shade": 2.0})
	# Belt with a steel buckle and cyan gem; hip plates.
	f.poly([[32, 60], [46, 60], [46, 63], [32, 63]], R.call(ORANGE))
	f.poly([[37, 59], [42, 59], [42, 64], [37, 64]], R.call(STEEL))
	f.dot(Vector2(39, 61), "3de0ee")
	f.dot(Vector2(40, 61), "b8f8ff")
	f.poly([[41, 63], [48, 63], [47, 69], [42, 69]], R.call(STEEL))
	f.poly([[30, 63], [36, 63], [35, 68], [31, 67]], Figure.far(R.call(STEEL), 0.12))


static func _head(f) -> void:
	var R := Figure.ramp
	f.part("head")
	f.grid(HEAD, HEAD_PAL, f.head_at, HEAD_NECK, Color("0b0f20"))
	# Orange blade crest rising from the brow, swept back.
	var o: Vector2 = f.head_at - Vector2(HEAD_NECK)
	var root := o + Vector2(17, 13)
	var tip := o + Vector2(6, -1)
	var dv := (tip - root).normalized()
	var n := Vector2(-dv.y, dv.x)
	f.poly([root + n * 2.2, root.lerp(tip, 0.5) + n * 2.0, tip, root.lerp(tip, 0.5) - n * 1.0, root - n * 1.2],
			R.call(ORANGE))
	var root2 := o + Vector2(18, 13)
	f.poly([root2 + Vector2(-1, 0), root2 + Vector2(2, -6), root2 + Vector2(3, -6), root2 + Vector2(2, 0)],
			R.call(ORANGE))
