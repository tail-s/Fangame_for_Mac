extends RefCounted
## ECHO at 2x (phase 15 remodel): a compact gunner in teal plate over a navy suit with
## purple trim, a purple diamond core, chunky teal boots, a purple scarf trailing from
## the collar and a pistol in each hand; a side-view head like IX's: spiky violet hair
## swept back, gold goggles pushed up over it, a teal ear headset and a violet eye.

const Figure = preload("res://tools/sprites/figures/figure.gd")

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
	"..K12233444555555556K..",
	".K112233444455556565K..",
	".K1122334445566c56c5K..",
	".K112tTTt1a5c5bfsEEEK..",
	".K11tTqTt1a55bfFoIEhK..",
	".K112tTt11ab5fFFfJJhhK.",
	".K112211111ab5fFFFFFFK.",
	".K11122211abcsfFFFFFK..",
	"..K1111111aab2fFFnnFK..",
	"...KKKKKKKKab1sfFFFFK..",
	"...........KKKKsffFK...",
	"...............KKKK....",
	".......................",
]
const HEAD_PAL := {"K": "0c0a1e", "1": "2e1a52", "2": "45286e", "3": "6a48b0", "4": "8a66d0", "5": "b89cf0",
		"6": "e6dcff", "t": "1e7a60", "T": "4fcf98", "q": "b78af3",
		"a": "45286e", "b": "9a78e0", "c": "d4c2ff",
		"n": "9a6650", "f": "c48a6a", "F": "e8b48c", "h": "ffd8b8",
		"E": "140f28", "I": "b78af3", "J": "6a48b0", "o": "ffffff"}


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
	f.part("scarf")
	f.poly([[35, 41], [30, 42], [24, 47], [16, 52], [10, 58], [13, 58], [18, 55], [15, 62], [21, 56], [27, 50],
			[33, 46]], R.call(PURPLE))
	f.poly([[33, 44], [27, 49], [22, 56], [20, 63], [24, 58], [29, 51]], Figure.far(R.call(PURPLE), 0.18))


static func _arm(f, side: String) -> void:
	var R := Figure.ramp
	var far := side == "f"
	var k := func(rp: Array) -> Array: return Figure.far(R.call(rp)) if far else R.call(rp)
	var sh: Vector2 = f.J(side + "_shoulder")
	var el: Vector2 = f.J(side + "_elbow")
	var ha: Vector2 = f.J(side + "_hand")
	var d := (ha - el).normalized()
	var n := Vector2(-d.y, d.x)
	f.part(side + "_fore")
	# Pistol held along the forearm, barrel past the fist.
	var g0 := ha + d * 1.0
	f.limb(g0 - n * 1.0, g0 + d * 11.0 - n * 0.4, 5.0, 4.2, k.call(GUN))
	f.limb(g0 + d * 9.0, g0 + d * 14.0, 2.6, 2.6, k.call(GUN).map(func(c): return c.lightened(0.15)))
	f.ellipse(g0 + d * 4.0 + n * 2.0, 1.2, 1.2, 0.0, k.call(PURPLE), {"line": false})
	f.ellipse(el, 3.0, 3.0, 0.0, k.call(SUIT))
	f.limb(el + d * 1.0, ha, 7.5, 9.0, k.call(TEAL))
	f.limb(el.lerp(ha, 0.75) - d * 0.8, el.lerp(ha, 0.75) + d * 0.8, 9.2, 9.2, k.call(PURPLE), {"shade": 2.0})
	f.ellipse(el.lerp(ha, 0.35), 2.0, 1.3, d.angle(), k.call(PLATE), {"line": false})
	f.ellipse(ha + d * 1.6, 3.4, 3.2, d.angle(), k.call(SUIT))
	f.part(side + "_upper")
	f.limb(sh, el, 6.5, 5.5, k.call(SUIT))
	# Round teal shoulder guard with a purple rim.
	f.part(side + "_pad")
	var o := sh
	if far:
		f.ellipse(o + Vector2(1, -1), 4.5, 4.0, 0.0, k.call(TEAL))
	else:
		f.ellipse(o + Vector2(-1, -1), 5.5, 4.8, -0.2, k.call(TEAL))
		f.ellipse(o + Vector2(0, -3), 3.0, 2.0, -0.2, k.call(PLATE), {"line": false})
		f.poly([o + Vector2(-7, 2), o + Vector2(5, 2), o + Vector2(4, 4.5), o + Vector2(-6, 4.5)], k.call(PURPLE))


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
	f.limb(hip + td * 3.0, hip + td * 10.0, 8.0, 6.5, k.call(TEAL))
	f.part(side + "_boot")
	var d := (ankle - knee).normalized()
	# Chunky teal boot: wide cuff under the knee, purple band, round toe.
	f.limb(knee + d * 1.5, ankle, 8.0, 10.0, k.call(TEAL))
	f.limb(knee + d * 5.0, ankle - d * 2.0, 3.0, 3.5, k.call(PLATE), {"line": false, "spec": false})
	f.ellipse(knee + Vector2(1, 0), 4.6, 4.0, 0.0, k.call(DARK))
	f.ellipse(knee + Vector2(2, -1), 1.6, 1.6, 0.0, k.call(PURPLE), {"line": false})
	f.limb(ankle + Vector2(-5, 0), ankle + Vector2(5, 0), 3.0, 3.0, k.call(PURPLE))
	f.poly([ankle + Vector2(-6, 1), ankle + Vector2(5, 1), ankle + Vector2(11, 4), ankle + Vector2(12, 8),
			ankle + Vector2(-6, 8)], k.call(TEAL))
	f.poly([ankle + Vector2(2, 2), ankle + Vector2(7, 3), ankle + Vector2(9, 5), ankle + Vector2(3, 5)],
			k.call(PLATE), {"line": false})
	f.poly([ankle + Vector2(-6, 6.5), ankle + Vector2(12, 6.5), ankle + Vector2(12, 8), ankle + Vector2(-6, 8)],
			k.call(DARK), {"line": false})


static func _torso(f) -> void:
	var R := Figure.ramp
	f.part("torso")
	var nk: Vector2 = f.J("neck")
	f.limb(nk + Vector2(0, -1), nk + Vector2(0, 6), 7.0, 8.0, R.call(SUIT))
	f.poly([[32, 51], [42, 51], [42, 61], [33, 61]], R.call(SUIT))
	# Compact teal vest: dark side plane, teal front, purple collar, belt, diamond core.
	f.poly([[30, 45], [37, 43], [45, 44], [47, 48], [46, 54], [41, 57], [34, 56], [30, 52]], R.call(TEAL))
	f.poly([[30, 46], [34, 45], [35, 55], [31, 53]], R.call(DARK), {"line": false})
	f.poly([[38, 45], [44, 45], [46, 48], [44, 53], [40, 55], [38, 52]], R.call(PLATE), {"line": false})
	f.poly([[41, 47], [43.5, 49.5], [41, 52], [38.5, 49.5]], R.call(PURPLE))
	f.dot(Vector2(41, 48), "f4ecff")
	f.poly([[33, 39], [41, 39], [43, 43], [32, 43]], R.call(PURPLE))
	f.poly([[31, 58], [43, 58], [43, 61], [31, 61]], R.call(PURPLE))
	f.poly([[35, 57.5], [39, 57.5], [39, 61.5], [35, 61.5]], R.call(GOLD))
	f.poly([[39, 61], [45, 61], [44, 66], [40, 66]], R.call(TEAL))


static func _head(f) -> void:
	var R := Figure.ramp
	f.part("head")
	var o: Vector2 = f.head_at - Vector2(HEAD_NECK)
	# Spiky hair swept back over the crown: broad spikes behind the hair mass, then
	# the top spikes in front of it.
	for sp in [[[8, 9], [-4, 3], [10, 15]], [[5, 13], [-6, 14], [7, 19]], [[4, 17], [-3, 23], [8, 21]]]:
		f.poly([o + Vector2(sp[0][0], sp[0][1]), o + Vector2(sp[1][0], sp[1][1]), o + Vector2(sp[2][0], sp[2][1])],
				R.call(HAIR))
	f.grid(HEAD, HEAD_PAL, f.head_at, HEAD_NECK, Color("0c0a1e"))
	for sp in [[[10, 7.5], [3, -3], [17, 9]], [[6, 9], [-3, 4], [12, 12]], [[15, 8], [19, 0], [20, 11]]]:
		f.poly([o + Vector2(sp[0][0], sp[0][1]), o + Vector2(sp[1][0], sp[1][1]), o + Vector2(sp[2][0], sp[2][1])],
				R.call(HAIR))
	# Gold goggles pushed up over the hair: strap and two lenses at the front.
	f.limb(o + Vector2(5, 11), o + Vector2(17, 9), 2.6, 2.6, R.call(GOLD))
	f.ellipse(o + Vector2(15, 9), 3.2, 2.8, 0.0, R.call(GOLD))
	f.ellipse(o + Vector2(15, 9), 1.8, 1.5, 0.0, R.call(PURPLE), {"line": false})
	f.ellipse(o + Vector2(19, 10), 2.4, 2.4, 0.0, R.call(GOLD))
	f.ellipse(o + Vector2(19, 10), 1.2, 1.2, 0.0, R.call(PURPLE), {"line": false})
