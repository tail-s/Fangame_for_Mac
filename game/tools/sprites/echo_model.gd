extends RefCounted
## ECHO — original design: compact teal gunner (heroic build, scaled down) with a
## purple core, spiky violet hair with gold goggles pushed up over it, a teal ear
## headset, sharp violet eyes, a purple scarf trailing from the collar and twin
## pistols. The aiming arm + pistol is its own sprite (16 angles); the small
## crawler form used by the copy ability is a separate 2-frame sprite.

const Raster = preload("res://tools/sprites/raster.gd")
const Rig = preload("res://tools/sprites/rig.gd")
const RIG := Rig.HERO

const LAYERS := ["back", "far_arm", "far_leg", "body", "near_leg", "head", "near_arm"]
const VARIANTS := ["default"]
const LAYER_SLOT := {"back": "body", "far_arm": "arm", "far_leg": "leg", "body": "body",
		"near_leg": "leg", "head": "head", "near_arm": "arm"}
const OUTLINE := Color("0c1426")
const RIG_SCALE := 0.92

const ARMOR := Color("4fcf98")
const PLATE := Color("2f8e78")
const ACCENT := Color("b78af3")
const VISOR := Color("f0b84a")
const SUIT := Color("2b3a5e")
const GUN := Color("3a4466")

const ANGLES := 16

## Hand-drawn head (X6-era 3/4 view), facing right; anchor (8, 10) at the head joint.
## Spiky violet hair swept back with gold goggles pushed up on top, bangs that dip
## in a V over the brow so the violet eyes scowl, teal ear headset (purple centre).
##   a b c hair  1-5 teal  q s purple  v w gold  f g h face  e i o eye  k suit
const HEAD := [
	"...a....a.......",
	"..aba..vwwvvwwv.",
	".abba.awqswwqsw.",
	".abbbbbvwwvvwwv.",
	"abbbbbbbbbbccbba",
	"abbbbbbfbbbbbbg.",
	"ab12332feebabeg.",
	"ab2qsq3fioegeig.",
	"ab2qqq3fiigggih.",
	".a12332fgggghfg.",
	"..ab..kfggggggf.",
	"...a..kfggffgf..",
	"........fgggf...",
]
const HEAD_PAL := {"1": Color("1e6650"), "2": Color("2f8e78"), "3": Color("4fcf98"), "4": Color("82e6b8"),
		"5": Color("c8fbe2"), "q": Color("b78af3"), "s": Color("e2d0ff"), "v": Color("a3681a"),
		"w": Color("f0b84a"), "x": Color("fff3c4"), "f": Color("c98a6a"), "g": Color("f0bd94"),
		"h": Color("ffdcc0"), "e": Color("1a1030"), "i": Color("a070f0"), "o": Color("ffffff"),
		"k": Color("2b3a5e"), "a": Color("2a1d4f"), "b": Color("4a3384"), "c": Color("7d62c4")}

## Body parts (stamps, facing right; drawn 1:1, so they are sized for the smaller
## frame), same keys as IX's kit:
##   1-5 teal  6-9 dark teal side plate  p q s purple  k l m undersuit
const BODY_PAL := {"1": "1e6650", "2": "2f8e78", "3": "4fcf98", "4": "82e6b8", "5": "c8fbe2",
		"6": "10283a", "7": "1a3c50", "8": "275866", "9": "3e7f88",
		"p": "6a44b0", "q": "b78af3", "s": "e2d0ff", "k": "1c2540", "l": "2b3a5e", "m": "3e5080"}
## Compact vest: dark side plane, teal front, purple collar, belt and diamond core.
const TORSO_ANCHOR := Vector2i(7, 10)
const TORSO := [
	"......kllk.....",
	".....kllmmk....",
	"....78pqqqs5...",
	"..77888344455..",
	".778883444q455.",
	".77888344qsq45.",
	".778883344q445.",
	"..7788833344...",
	"...77883344....",
	"..pqqqqqqqqs...",
	"..1122233k234..",
	"...1122k2233...",
]
## Rounded shoulder guard with a purple rim.
const PAD_ANCHOR := Vector2i(4, 2)
const PAD := [
	"..1234..",
	".1123345",
	"11223345",
	"1122334.",
	".pqqqqs.",
]
## Chunky boot, purple ankle light.
const BOOT_ANCHOR := Vector2i(5, 1)
const BOOT := [
	"..12344.....",
	".11233445...",
	".1pq3344455.",
	"11qs23344455",
	"111222333444",
	".66777888899",
	".kkkkkkkkkkk",
]
const BOOT_DOWN_ANCHOR := Vector2i(3, 1)
const BOOT_DOWN := [
	".123344..",
	".1223344.",
	".11223344",
	"..1122334",
	"...667789",
	"....6678.",
	".....67..",
]

var _r: Raster
var _far := false
var _pal := {}


func ramp(c: Color) -> Array:
	return Raster.ramp_from(c.darkened(0.22) if _far else c)


func has_layer(_layer: String, _variant: String) -> bool:
	return true


func _use_pal() -> void:
	_pal = {}
	for k in BODY_PAL:
		_pal[k] = Color(BODY_PAL[k]).darkened(0.24) if _far else Color(BODY_PAL[k])


func _kr(keys: Array) -> Array:
	return [Color(_pal[keys[0]]).darkened(0.4), _pal[keys[0]], _pal[keys[1]], _pal[keys[2]], _pal[keys[3]]]


func _st(grid: Array, at: Vector2, anchor: Vector2i, opts := {}) -> void:
	opts["line"] = Color(_pal["1"]).darkened(0.45)
	_r.stamp(grid, _pal, at, anchor, opts)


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
	var s: float = j.scale
	match layer:
		"back":
			_scarf(j)
		"far_arm":
			_arm(j, "f", s)
		"near_arm":
			_arm(j, "n", s)
		"far_leg":
			_leg(j, "f", s)
		"near_leg":
			_leg(j, "n", s)
		"body":
			_body(j, s)
		"head":
			_head(j, s)


func _head(j: Dictionary, s: float) -> void:
	var c: Vector2 = j.head + Vector2(0, -0.5)
	_r.stamp(HEAD, HEAD_PAL, c.round(), Vector2i(8, 10), {"line": ARMOR.darkened(0.6)})


func _body(j: Dictionary, _s: float) -> void:
	_st(TORSO, (j.pelvis as Vector2).round(), TORSO_ANCHOR, {"shear": clampf(j.lean, -0.6, 0.8)})


## Purple scarf: knot at the back of the collar, two tails streaming back and
## lifting the faster ECHO moves (lean), with a light edge.
func _scarf(j: Dictionary) -> void:
	var root: Vector2 = j.neck + Vector2(-4.0, 1.0).rotated(j.lean)
	var lift: float = clampf(j.lean * 1.6, 0.0, 1.0)
	var purple := Raster.ramp_from(ACCENT)
	for k in 2:
		var ang := 0.95 + lift * 0.55 - k * 0.3
		var dir := Vector2(-sin(ang), cos(ang))
		var nrm := Vector2(-dir.y, dir.x)
		var len := 10.5 - k * 2.5 + lift * 3.0
		var mid := root + dir * len * 0.5 + nrm * (0.8 if k == 0 else -0.6)
		var tip := root + dir * len
		_r.poly(PackedVector2Array([root + nrm * 1.8, mid + nrm * 1.5, tip + nrm * 0.4, tip - dir * 0.4 - nrm * 1.4,
				mid - nrm * 1.2, root - nrm * 1.6]), purple if k == 0 else Raster.ramp_from(ACCENT.darkened(0.25)))
	_r.ellipse(root, 2.0, 1.7, 0.0, purple)


func _arm(j: Dictionary, side: String, _s: float) -> void:
	var sh: Vector2 = j[side + "_shoulder"]
	var el: Vector2 = j[side + "_elbow"]
	var ha: Vector2 = j[side + "_hand"]
	_r.limb(sh, el, 3.0, 2.8, _kr(["k", "l", "m", "m"]))
	_forearm(el, ha, -j[side + "_fore_angle"])
	if side == "f":
		# Second pistol in the far hand, along the forearm.
		var d := (ha - el).normalized()
		_r.limb(ha + d * 0.5, ha + d * 5.0, 2.6, 2.2, ramp(GUN))
	_st(PAD, sh.round(), PAD_ANCHOR)


## Teal gauntlet with a purple cuff, dark glove.
func _forearm(el: Vector2, ha: Vector2, angle: float) -> void:
	_r.limb(el, ha, 4.2, 5.4, _kr(["1", "3", "4", "5"]))
	_r.ellipse(el.lerp(ha, 0.78), 2.6, 1.0, angle, _kr(["p", "q", "s", "s"]), {"line": false, "shade": 2.0})
	_r.ellipse(ha + (ha - el).normalized() * 1.1, 1.9, 1.9, 0.0, _kr(["k", "l", "m", "m"]))


## Leg: dark thigh, dark teal knee pad, boot shaft with a purple rim, chunky boot.
func _leg(j: Dictionary, side: String, _s: float) -> void:
	var hip: Vector2 = j[side + "_hip"]
	var knee: Vector2 = j[side + "_knee"]
	var ankle: Vector2 = (j[side + "_ankle"] as Vector2).round()
	_r.limb(hip, knee, 4.2, 3.8, _kr(["k", "l", "m", "m"]))
	var dir := (ankle - knee).normalized()
	var ka: float = -j[side + "_shin_angle"]
	_r.ellipse(knee - dir * 0.3, 2.2, 2.0, ka, _kr(["6", "7", "8", "9"]))
	_r.limb(knee + dir * 1.1, ankle, 6.2, 5.4, _kr(["1", "3", "4", "5"]))
	_r.ellipse(knee + dir * 1.4, 3.2, 1.0, ka, _kr(["p", "q", "s", "s"]), {"shade": 2.0})
	if j[side + "_foot"] < -0.3:
		_st(BOOT_DOWN, ankle, BOOT_DOWN_ANCHOR)
	else:
		_st(BOOT, ankle, BOOT_ANCHOR)


## Pistol arm (shoulder at the origin, 16 angles) and the crawler form (2 frames).
func extras() -> Array:
	var angles := []
	for i in ANGLES:
		angles.append(snappedf(TAU * i / ANGLES, 0.0001))
	return [
		{"name": "pistol", "cell": Vector2i(32, 32), "origin": Vector2(16, 16), "angles": angles},
		{"name": "mini", "cell": Vector2i(20, 16), "origin": Vector2(10, 15), "angles": [0.0, 1.0]},
	]


func draw_extra(r: Raster, name: String, origin: Vector2, _v: String, angle: float) -> void:
	_r = r
	_r.selout = true
	_far = false
	_use_pal()
	if name == "pistol":
		var dir := Vector2.RIGHT.rotated(angle)
		var nrm := Vector2(-dir.y, dir.x)
		# Elbow dropped so the gun sits at the shot line (echo_attack.gd: 15 px
		# above the feet), below the heroic build's shoulder.
		var el := origin + dir.rotated(1.3) * 5.8
		var ha := el + dir * 4.5
		_r.limb(origin, el, 3.0, 2.8, _kr(["k", "l", "m", "m"]))
		_r.limb(el, ha, 4.2, 5.4, _kr(["1", "3", "4", "5"]))
		# Pistol: body, barrel, purple sight.
		_r.limb(ha - dir * 0.5, ha + dir * 5.5, 3.4, 3.0, ramp(GUN))
		_r.limb(ha + dir * 5.0, ha + dir * 8.0, 1.8, 1.8, ramp(GUN.lightened(0.2)))
		_r.ellipse(ha + dir * 2.5 - nrm * 1.6, 0.9, 0.9, 0.0, ramp(ACCENT), {"line": false, "shade": 2.0})
		_r.ellipse(ha, 1.9, 1.9, 0.0, _kr(["k", "l", "m", "m"]))
		# The shoulder guard stays on while the arm is swapped for the pistol arm.
		_st(PAD, origin.round(), PAD_ANCHOR)
	elif name == "mini":
		var step := int(angle)
		# Little crawler: round shell, gold eye, antenna, four legs.
		for k in 4:
			var lx := origin.x - 5.0 + k * 3.3
			var lift := 1.0 if (k + step) % 2 == 0 else 0.0
			_r.limb(Vector2(lx, origin.y - 5.0), Vector2(lx + (1.5 if k >= 2 else -1.5), origin.y - 0.6 - lift),
					1.6, 1.4, ramp(SUIT.lightened(0.2)))
		_r.ellipse(origin + Vector2(0, -6.5), 6.0, 4.6, 0.0, ramp(ARMOR))
		_r.poly(PackedVector2Array([origin + Vector2(1.5, -8.0), origin + Vector2(5.4, -8.0),
				origin + Vector2(5.4, -6.0), origin + Vector2(1.5, -6.0)]), Raster.ramp_from(VISOR), {"line": false, "shade": 2.0})
		_r.limb(origin + Vector2(-1.5, -10.0), origin + Vector2(-4.5, -13.5), 1.4, 1.0, ramp(ACCENT))
