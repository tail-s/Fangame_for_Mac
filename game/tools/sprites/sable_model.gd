extends RefCounted
## SABLE — original design: tall, slim gunmetal swordsman (heroic build, rig.gd
## HERO) with orange trim, a sharp-eyed open X6-era face, silver bangs and a long
## silver ponytail, an orange blade crest, angular swept pauldrons, a diagonal chest
## strap, long coat tails and a saber worn across the back. The swinging arm +
## blade is its own sprite (16 angles) so slashes rotate cleanly.

const Raster = preload("res://tools/sprites/raster.gd")
const Rig = preload("res://tools/sprites/rig.gd")
const RIG := Rig.HERO

const LAYERS := ["back", "far_arm", "far_leg", "body", "near_leg", "head", "near_arm"]
const VARIANTS := ["default"]
const LAYER_SLOT := {"back": "body", "far_arm": "arm", "far_leg": "leg", "body": "body",
		"near_leg": "leg", "head": "head", "near_arm": "arm"}
const OUTLINE := Color("0b0f20")

const ARMOR := Color("7480b4")
const PLATE := Color("a3aed6")
const ACCENT := Color("f08a3a")
const VISOR := Color("3de0ee")
const SUIT := Color("222844")
const MASK := Color("2e3458")
const COAT := Color("4a5384")
const BLADE := Color("c9fbff")
const HAIR := Color("dde3f2")

const ANGLES := 16

## Hand-drawn head (X6-era 3/4 view), facing right; anchor (8, 10) at the head joint.
## Gundam-style brow: the orange rim drops in a V to a gem over the nose, so the
## sharp cyan eyes sit under a scowl; silver bangs, orange ear sensor, an orange
## blade crest (CREST); the ponytail is on the back layer.
##   1-5 steel  6-9 dark side plate  p q s orange  b c hair  f g h skin  e i o eye (lash, iris, glint)
const HEAD := [
	".....11233445...",
	"...11233344445..",
	"..1122333444455.",
	".112233344444445",
	"1122333q444s44q5",
	"1677782bqq4s4qg4",
	"167pq87beeqsqeg4",
	"17qsq87cioegeig3",
	"167pq87biigggih3",
	"1677782fgggghfg2",
	"1166672fggggggf.",
	".111122fggffgf..",
	"........fgggf...",
]
## Blade crest: a single orange blade rising from the brow gem, swept back like a
## sword tip above the helmet (anchor = root on the gem).
const CREST := [
	"ss......",
	"sqq.....",
	".pqq....",
	"..pqq...",
	"...pqq..",
	"....pqq.",
	".....pqs",
]
const HEAD_PAL := {"1": Color("4a5384"), "2": Color("6a76a8"), "3": Color("93a0cf"), "4": Color("bcc6e8"),
		"5": Color("eef1fc"), "6": Color("262c52"), "7": Color("3a4272"), "8": Color("525c92"), "9": Color("7480b4"),
		"p": Color("a8501c"), "q": Color("f08a3a"), "s": Color("ffc28a"),
		"k": Color("1e2240"), "l": Color("2c3354"), "m": Color("3c4570"),
		"f": Color("c48a6a"), "g": Color("e8b48c"), "h": Color("ffd8b8"), "e": Color("141428"), "i": Color("3de0ee"),
		"o": Color("ffffff"), "b": Color("b7c0da"), "c": Color("eef2ff")}

## Body parts (stamps, facing right), same keys as IX's kit:
##   1-5 steel  6-9 dark indigo plate  p q s orange  k l m undersuit
const BODY_PAL := {"1": "4a5384", "2": "6a76a8", "3": "93a0cf", "4": "bcc6e8", "5": "eef1fc",
		"6": "262c52", "7": "3a4272", "8": "525c92", "9": "7480b4",
		"p": "a8501c", "q": "f08a3a", "s": "ffc28a", "k": "141830", "l": "222844", "m": "343c60"}
## Slim chest: indigo side plane, steel front, orange collar and belt, narrow
## waist. Anchor = pelvis.
const TORSO_ANCHOR := Vector2i(8, 11)
const TORSO := [
	".......kllk......",
	"......kllmmk.....",
	"....78qqqqqs5....",
	"..778883444455...",
	".77888344444555..",
	".778883344444455.",
	".778883334444455.",
	"..7788833344445..",
	"...778883344.....",
	"....7788834......",
	"...pqqqqqqqqqs...",
	"...1122233k2334..",
	"....11222k2233...",
]
## Angular pauldron swept up at the back, thick orange edges.
const PAD_ANCHOR := Vector2i(4, 2)
const PAD := [
	"qq.......",
	"sqq4455..",
	".qq34455s",
	".p234455s",
	".1223344.",
	".pqqqqqs.",
	"..ppppp..",
]
## Slim boot: pointed toe, orange ankle guard.
const BOOT_ANCHOR := Vector2i(5, 1)
const BOOT := [
	"..12344......",
	".1123344.....",
	".122334445...",
	"1122233344455",
	"111222233344.",
	".6677778888..",
	".kkkkkkkkkk..",
]
const BOOT_DOWN_ANCHOR := Vector2i(4, 1)
const BOOT_DOWN := [
	".1233445..",
	".12233445.",
	".112233445",
	"..11223344",
	"...1122334",
	"....667789",
	".....6678.",
	"......67..",
]

var _r: Raster
var _far := false
var _pal := {}


func ramp(c: Color) -> Array:
	return Raster.ramp_from(c.darkened(0.22) if _far else c)


func _use_pal() -> void:
	_pal = {}
	for k in BODY_PAL:
		_pal[k] = Color(BODY_PAL[k]).darkened(0.24) if _far else Color(BODY_PAL[k])


func _kr(keys: Array) -> Array:
	return [Color(_pal[keys[0]]).darkened(0.4), _pal[keys[0]], _pal[keys[1]], _pal[keys[2]], _pal[keys[3]]]


func _st(grid: Array, at: Vector2, anchor: Vector2i, opts := {}) -> void:
	opts["line"] = Color(_pal["1"]).darkened(0.45)
	_r.stamp(grid, _pal, at, anchor, opts)


func has_layer(_layer: String, _variant: String) -> bool:
	return true


func _pts(at: Vector2, angle: float, local: Array, s := 1.0) -> PackedVector2Array:
	var out := PackedVector2Array()
	for q in local:
		out.append(at + (q * s).rotated(angle))
	return out


func draw(r: Raster, j: Dictionary, layer: String, _variant: String) -> void:
	_r = r
	_r.selout = true
	_far = layer.begins_with("far")
	_use_pal()
	match layer:
		"back":
			_back(j)
		"far_arm":
			_arm(j, "f")
		"near_arm":
			_arm(j, "n")
		"far_leg":
			_leg(j, "f")
		"near_leg":
			_leg(j, "n")
		"body":
			_body(j)
		"head":
			_head(j)


func _back(j: Dictionary) -> void:
	_hair(j)
	var p: Vector2 = j.pelvis
	var a: float = j.lean
	# Saber across the back: hilt over the back shoulder, sheath down past the hip.
	var top: Vector2 = p + Vector2(-4.0, -13.0).rotated(a)
	var bottom: Vector2 = p + Vector2(-10.0, 2.0).rotated(a)
	var up := (top - bottom).normalized()
	_r.limb(top, bottom, 2.6, 2.2, ramp(MASK.lightened(0.15)))
	_r.limb(bottom - up * 0.2, bottom + up * 1.6, 2.8, 2.8, ramp(ACCENT))
	_r.limb(top + up * 0.4, top + up * 1.4, 4.2, 4.2, ramp(ACCENT))
	_r.limb(top + up * 1.4, top + up * 5.0, 1.8, 1.8, ramp(SUIT.lightened(0.25)))
	# Long coat tails hanging from the back of the belt; they trail when moving.
	var sway: float = clampf(j.lean * 1.5, 0.0, 1.0)
	for k in 3:
		var root: Vector2 = p + Vector2(-3.0 - k * 1.6, -1.2).rotated(a)
		var dir := Vector2(0, 1).rotated(0.28 + sway + k * 0.16)
		var len := 11.0 - k * 1.8
		var nrm := Vector2(-dir.y, dir.x)
		var col: Color = [COAT.lightened(0.12), COAT, COAT.darkened(0.15)][k]
		_r.poly(PackedVector2Array([root + nrm * 2.2, root - nrm * 2.0, root + dir * len - nrm * 1.0,
				root + dir * (len + 1.6), root + dir * len + nrm * 1.6]), ramp(col))
		if k == 0:
			# Orange hem along the front tail's edge.
			_r.poly(PackedVector2Array([root + dir * len * 0.55 + nrm * 1.9, root + dir * len + nrm * 1.6,
					root + dir * (len + 1.6), root + dir * (len + 0.6) + nrm * 0.4, root + dir * len * 0.55 + nrm * 0.9]),
					ramp(ACCENT), {"line": false, "shade": 2.0})


## Long silver ponytail from the back of the helmet to the waist; it trails further
## back the more SABLE leans into a run or dash.
func _hair(j: Dictionary) -> void:
	var c: Vector2 = j.head
	var a: float = j.head_angle * 0.6 + clampf(j.lean, -0.2, 0.9) * 0.9
	# Bushy outline with jagged ends, then two darker inner strands for depth.
	_r.poly(_pts(c, a, [Vector2(-3, -9), Vector2(-9, -8), Vector2(-13, -3), Vector2(-15, 3), Vector2(-17, 10),
			Vector2(-14, 8), Vector2(-15, 16), Vector2(-12, 12), Vector2(-11, 21), Vector2(-9, 13), Vector2(-8, 6),
			Vector2(-6, 0), Vector2(-5, -4)]), ramp(HAIR))
	_r.poly(_pts(c, a, [Vector2(-8, -5), Vector2(-11, -1), Vector2(-13, 6), Vector2(-13, 11), Vector2(-11, 5),
			Vector2(-9, -1)]), ramp(HAIR.darkened(0.3)), {"line": false})
	_r.poly(_pts(c, a, [Vector2(-10, 4), Vector2(-11, 10), Vector2(-11, 16), Vector2(-10, 10)]),
			ramp(HAIR.darkened(0.3)), {"line": false})


func _head(j: Dictionary) -> void:
	var c: Vector2 = (j.head as Vector2).round()
	_r.stamp(HEAD, HEAD_PAL, c, Vector2i(8, 10), {"line": ARMOR.darkened(0.6)})
	_r.stamp(CREST, HEAD_PAL, c + Vector2(3, -6), Vector2i(6, 6), {"line": ARMOR.darkened(0.6)})


func _body(j: Dictionary) -> void:
	_st(TORSO, (j.pelvis as Vector2).round(), TORSO_ANCHOR, {"shear": clampf(j.lean, -0.6, 0.8)})


func _arm(j: Dictionary, side: String) -> void:
	var sh: Vector2 = j[side + "_shoulder"]
	var el: Vector2 = j[side + "_elbow"]
	var ha: Vector2 = j[side + "_hand"]
	_r.limb(sh, el, 3.2, 2.8, _kr(["k", "l", "m", "m"]))
	_forearm(el, ha, -j[side + "_fore_angle"])
	_st(PAD, sh.round(), PAD_ANCHOR)


## Slim gauntlet with an orange cuff, dark fist.
func _forearm(el: Vector2, ha: Vector2, angle: float) -> void:
	_r.limb(el, ha, 4.4, 5.8, _kr(["1", "3", "4", "5"]))
	_r.ellipse(el.lerp(ha, 0.8), 2.9, 1.0, angle, _kr(["p", "q", "s", "s"]), {"line": false, "shade": 2.0})
	_r.ellipse(ha + (ha - el).normalized() * 1.3, 2.1, 2.1, 0.0, _kr(["6", "7", "8", "9"]))


## Leg: dark thigh, pointed knee guard, long boot with an orange rim, pointed toe.
func _leg(j: Dictionary, side: String) -> void:
	var hip: Vector2 = j[side + "_hip"]
	var knee: Vector2 = j[side + "_knee"]
	var ankle: Vector2 = (j[side + "_ankle"] as Vector2).round()
	var armor := _kr(["1", "3", "4", "5"])
	_r.limb(hip, knee, 4.6, 4.0, _kr(["k", "l", "m", "m"]))
	var dir := (ankle - knee).normalized()
	var ka: float = -j[side + "_shin_angle"]
	_r.limb(knee + dir * 1.0, ankle, 6.6, 5.4, armor)
	_r.ellipse(knee + dir * 1.6, 3.4, 1.4, ka, _kr(["p", "q", "s", "s"]), {"shade": 2.0})
	var kp := func(x: float, y: float) -> Vector2:
		return knee + Vector2(x, y).rotated(ka)
	_r.poly(PackedVector2Array([kp.call(-2.0, -2.0), kp.call(2.0, -3.0), kp.call(3.8, -0.6),
			kp.call(1.8, 1.8), kp.call(-2.0, 1.6)]), _kr(["3", "4", "5", "5"]))
	if j[side + "_foot"] < -0.3:
		_st(BOOT_DOWN, ankle, BOOT_DOWN_ANCHOR)
	else:
		_st(BOOT, ankle, BOOT_ANCHOR)


## Sword arm: shoulder at the origin, arm + saber pointing along `angle`
## (0 = forward, + = clockwise / downwards).
func extras() -> Array:
	var angles := []
	for i in ANGLES:
		angles.append(snappedf(TAU * i / ANGLES, 0.0001))
	return [{"name": "saber", "cell": Vector2i(56, 56), "origin": Vector2(28, 28), "angles": angles}]


func draw_extra(r: Raster, name: String, origin: Vector2, _v: String, angle: float) -> void:
	if name != "saber":
		return
	_r = r
	_r.selout = true
	_far = false
	_use_pal()
	var dir := Vector2.RIGHT.rotated(angle)
	var nrm := Vector2(-dir.y, dir.x)
	var el := origin + dir * 4.2 + nrm * 0.6
	var ha := origin + dir * 8.4
	_r.limb(origin, el, 3.2, 2.8, _kr(["k", "l", "m", "m"]))
	_r.limb(el, ha, 4.4, 5.8, _kr(["1", "3", "4", "5"]))
	_r.ellipse(el.lerp(ha, 0.8), 2.9, 1.0, -angle, _kr(["p", "q", "s", "s"]), {"line": false, "shade": 2.0})
	# Blade first (behind the fist), then guard and fist.
	var b0 := ha + dir * 2.0
	var b1 := ha + dir * 19.0
	_r.poly(PackedVector2Array([b0 + nrm * 1.6, b1 + nrm * 0.9, b1 + dir * 2.2, b1 - nrm * 0.9, b0 - nrm * 1.6]),
			[Color("1d8fa0"), Color("5fe7f0"), BLADE, Color("eaffff"), Color.WHITE], {"line": false})
	_r.limb(ha + dir * 0.6 - nrm * 2.4, ha + dir * 0.6 + nrm * 2.4, 1.6, 1.6, ramp(ACCENT))
	_r.ellipse(ha, 2.1, 2.1, 0.0, _kr(["6", "7", "8", "9"]))
	# The pauldron stays on while the arm is swapped for the sword arm.
	_st(PAD, origin.round(), PAD_ANCHOR)
