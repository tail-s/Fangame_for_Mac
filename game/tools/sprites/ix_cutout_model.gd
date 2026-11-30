extends RefCounted
## IX at 2x resolution (phase 15): one finished standing drawing per armor in
## tools/sprites/art/ (traced from the armor design sheet, with IX's own head and the
## armor's crest pieces), re-posed for every animation frame by the cutout rig
## (cutout.gd). Armors differ in shape, not just colour: Brave wears a cape, Boost
## green crystal wings, Defense heavy plates and a shield, Ranger a long coat and a
## rifle held in both hands, Ultimate a fan of crystal wings.
##   art/ix_<armor>.png    standing drawing (texels; the soles on the `ground` row)
##   art/ix_<armor>.json   joints     rig joint positions in the drawing
##                         ground     sole row
##                         polys      ordered [[part, outline], ...]; pixels no outline
##                                    holds go to the nearest bone
##                         rigid      parts held still against the torso in every frame
##                                    (a shield arm, both arms on a rifle)
##                         accessories  name -> {layer, attach, hinge, move, amount}:
##                                    extra parts on a hinge, carried by `attach` ("torso"
##                                    or a body part) and swung by the pose's "flow" (cape,
##                                    coat) or "wing" (wings) times `amount` radians
##                         muzzle     rifle muzzle in the drawing (else the fist)
## Each armor bakes with its own bone lengths (measured from its joints), and its idle
## frames take the drawing's own pose.

const Raster = preload("res://tools/sprites/raster.gd")
const Cutout = preload("res://tools/sprites/cutout.gd")
const ArmorData = preload("res://scripts/armor/armor_data.gd")

const ART := "res://tools/sprites/art/"
## Cell in texels (2 texels per world pixel); origin = between the feet on the ground.
## Room above and around the body for the enlarged wings (accessory "scale").
const CELL := Vector2i(144, 128)
const ORIGIN := Vector2(72, 120)
## Texels per world pixel (sprite_visual draws the sheet at 1 / RES).
const RES := 2
const RIG_SCALE := 2.0
## Shared stride settings (bone lengths come from each drawing, see variant_rig()).
const RIG := {"thigh": 6.0, "shin": 11.6, "torso": 9.0, "pelvis_y": -23.0, "near_sx": -6.0, "far_sx": 3.0,
		"shoulder_drop": 2.0, "near_hx": -2.5, "far_hx": 2.0, "stance": 2.0}

const LAYERS := ["wings", "far_arm", "far_leg", "body", "near_leg", "head", "near_arm"]
const VARIANTS := ArmorData.ARMORS
const LAYER_SLOT := {"wings": "body", "far_arm": "arm", "far_leg": "leg", "body": "body",
		"near_leg": "leg", "head": "head", "near_arm": "arm"}
const OUTLINE := Color("070a1a")

var _cut := {}  # variant -> Cutout
var _data := {}  # variant -> json


func data(v: String) -> Dictionary:
	if not _data.has(v):
		var path := ART + "ix_%s.json" % v
		if not FileAccess.file_exists(path):
			path = ART + "ix_neutral.json"
		_data[v] = JSON.parse_string(FileAccess.get_file_as_string(path))
	return _data[v]


func _cutout(v: String):
	if _cut.has(v):
		return _cut[v]
	var path := ART + "ix_%s.png" % v
	if not FileAccess.file_exists(path):
		path = ART + "ix_neutral.png"
	var img := Image.load_from_file(ProjectSettings.globalize_path(path))
	var d := data(v)
	var c := Cutout.new()
	c.setup(img, d.joints, d.get("polys", []), d.get("accessories", {}))
	_cut[v] = c
	return c


func has_layer(layer: String, v: String) -> bool:
	if Cutout.LAYER_PARTS.has(layer):
		return true
	for a in data(v).get("accessories", {}).values():
		if a.layer == layer:
			return true
	return false


static func _v2(a) -> Vector2:
	return Vector2(a[0], a[1])


## HUD face window (34 x 30 texels on the head layer): its top-left corner relative
## to the neck joint. "head_at" in the drawing's JSON is the point under the chin the
## head was pasted at (the heads are drawn on their own, see _in_mask in cutout.gd).
func face_offset(v: String) -> Vector2:
	var d := data(v)
	var neck := _v2(d.joints.neck)
	return _v2(d.get("head_at", d.joints.neck)) - neck + Vector2(-22, -25)


## Bone lengths and offsets measured on the drawing (rig units, i.e. texels / RIG_SCALE),
## plus the drawing's own standing pose for the idle frames.
func variant_rig(v: String) -> Dictionary:
	var d := data(v)
	var j: Dictionary = d.joints
	var s := RIG_SCALE
	var pelvis := _v2(j.pelvis)
	var neck := _v2(j.neck)
	var up := (neck - pelvis).normalized()
	var lean := atan2(up.x, -up.y)
	var orth := up.orthogonal()
	var torso := neck.distance_to(pelvis) / s
	var rig := {
		"torso": torso,
		"pelvis_y": (pelvis.y - float(d.ground)) / s,
		"thigh": (_v2(j.n_knee).distance_to(_v2(j.n_hip)) + _v2(j.f_knee).distance_to(_v2(j.f_hip))) / (2.0 * s),
		"shin": (_v2(j.n_ankle).distance_to(_v2(j.n_knee)) + _v2(j.f_ankle).distance_to(_v2(j.f_knee))) / (2.0 * s),
		"upper": (_v2(j.n_elbow).distance_to(_v2(j.n_shoulder)) + _v2(j.f_elbow).distance_to(_v2(j.f_shoulder))) / (2.0 * s),
		"fore": (_v2(j.n_hand).distance_to(_v2(j.n_elbow)) + _v2(j.f_hand).distance_to(_v2(j.f_elbow))) / (2.0 * s),
		"neck": maxf(_v2(j.head).distance_to(neck) / s, 1.0),
		"near_hx": (_v2(j.n_hip).x - pelvis.x) / s,
		"far_hx": (_v2(j.f_hip).x - pelvis.x) / s,
		"hip_y": ((_v2(j.n_hip).y + _v2(j.f_hip).y) * 0.5 - pelvis.y) / s,
	}
	var drops := []
	for side in ["n", "f"]:
		var o := (_v2(j[side + "_shoulder"]) - pelvis) / s
		rig["near_sx" if side == "n" else "far_sx"] = -o.dot(orth)
		drops.append(torso - o.dot(up))
	rig["shoulder_drop"] = (drops[0] + drops[1]) * 0.5
	var idle := {"lean": lean, "head": atan2(_v2(j.head).x - neck.x, neck.y - _v2(j.head).y) - lean}
	for side in ["n", "f"]:
		var hip := _v2(j[side + "_hip"])
		var knee := _v2(j[side + "_knee"])
		var ankle := _v2(j[side + "_ankle"])
		var ha := atan2(knee.x - hip.x, knee.y - hip.y)
		var ka := atan2(ankle.x - knee.x, ankle.y - knee.y)
		idle[side + "h"] = ha
		idle[side + "k"] = ha - ka
		var sh := _v2(j[side + "_shoulder"])
		var el := _v2(j[side + "_elbow"])
		var hand := _v2(j[side + "_hand"])
		var sa := atan2(el.x - sh.x, el.y - sh.y)
		var ea := atan2(hand.x - el.x, hand.y - el.y)
		idle[side + "s"] = sa - lean
		idle[side + "e"] = ea - sa
	return {"rig": rig, "idle": idle}


## Source -> cell transform of the torso (or of a body part): [source origin, cell
## origin, rotation].
func _xf(owner: String, j: Dictionary, c, rigid: Array) -> Array:
	if owner == "torso" or rigid.has(owner):
		var sp: Vector2 = c.joints.pelvis
		var sn: Vector2 = c.joints.neck
		return [sp, j.pelvis, (j.neck - j.pelvis).angle() - (sn - sp).angle()]
	for def in Cutout.PARTS:
		if def[0] == owner:
			var a: Vector2 = c.joints[def[1]]
			var b: Vector2 = c.joints[def[2]]
			return [a, j[def[1]], (j[def[2]] - j[def[1]]).angle() - (b - a).angle()]
	return [Vector2.ZERO, Vector2.ZERO, 0.0]


func _place(part: String, j: Dictionary, c, d: Dictionary) -> Array:
	var p: Dictionary = c.parts[part]
	var rigid: Array = d.get("rigid", [])
	var acc: Dictionary = d.get("accessories", {})
	if acc.has(part):
		var a: Dictionary = acc[part]
		var xf := _xf(a.attach, j, c, rigid)
		var swing := 0.0
		if a.get("move", "") != "":
			swing = float(a.get("amount", 0.0)) * float(j.get(a.move, 0.0))
		return [xf[1] + (p.pivot - xf[0]).rotated(xf[2]), (p.child - p.pivot).rotated(xf[2] + swing)]
	if rigid.has(part):
		var xf := _xf("torso", j, c, rigid)
		return [xf[1] + (p.pivot - xf[0]).rotated(xf[2]), (p.child - p.pivot).rotated(xf[2])]
	for def in Cutout.PARTS:
		if def[0] == part:
			return [j[def[1]], j[def[2]] - j[def[1]]]
	return [Vector2.ZERO, Vector2.DOWN]


## Parts of `layer` for this armor, back to front: accessories marked "behind" first,
## then the body parts, then the other accessories.
func _layer_parts(layer: String, v: String) -> Array:
	var out := []
	var acc: Dictionary = data(v).get("accessories", {})
	for name in acc:
		if acc[name].layer == layer and acc[name].get("behind", false):
			out.append(name)
	out.append_array(Cutout.LAYER_PARTS.get(layer, []))
	for name in acc:
		if acc[name].layer == layer and not acc[name].get("behind", false):
			out.append(name)
	return out


func draw(r: Raster, j: Dictionary, layer: String, variant: String) -> void:
	var c = _cutout(variant)
	var d := data(variant)
	var acc: Dictionary = d.get("accessories", {})
	for part in _layer_parts(layer, variant):
		var at_dir := _place(part, j, c, d)
		var sc: float = float(acc[part].get("scale", 1.0)) if acc.has(part) else 1.0
		c.draw_part(r.img, part, at_dir[0], at_dir[1], sc)


# --- weapon arm --------------------------------------------------------------------------

const EXTRA_CELL := Vector2i(96, 56)
const EXTRA_ORIGIN := Vector2(24, 20)


func extras() -> Array:
	var tips := {}
	for v in VARIANTS:
		tips[v] = _arm_tip(v)
	return [{"name": "buster", "cell": EXTRA_CELL, "origin": EXTRA_ORIGIN, "tip": tips["neutral"], "tips": tips}]


## The near arm held out forward (upper arm slightly down, forearm level), or for an
## armor holding its weapon in both hands, the arm and weapon as drawn with the torso
## upright. Returns [[part, at, dir], ...] relative to the shoulder at `origin`, and
## the muzzle.
func _arm_layout(v: String, origin: Vector2) -> Dictionary:
	var c = _cutout(v)
	var d := data(v)
	var rigid: Array = d.get("rigid", [])
	var items := []
	var tip: Vector2
	if rigid.has("n_upper"):
		# Torso upright, source shoulder on the origin.
		var sp: Vector2 = c.joints.pelvis
		var sn: Vector2 = c.joints.neck
		var rot := Vector2.UP.angle() - (sn - sp).angle()
		var sh: Vector2 = c.joints.n_shoulder
		for part in ["n_fore", "n_upper"] + _arm_accessories(v):
			var p: Dictionary = c.parts[part]
			items.append([part, origin + (p.pivot - sh).rotated(rot), (p.child - p.pivot).rotated(rot)])
		var m: Vector2 = _v2(d.muzzle) if d.has("muzzle") else c.joints.n_hand
		tip = origin + (m - sh).rotated(rot)
		return {"items": items, "tip": tip, "light": tip}
	else:
		var j: Dictionary = c.joints
		var upper: float = j.n_elbow.distance_to(j.n_shoulder)
		var fore: float = j.n_hand.distance_to(j.n_elbow)
		var up := Vector2(sin(1.25), cos(1.25))
		var elbow := origin + up * upper
		items.append(["n_fore", elbow, Vector2(1, 0.05)])
		items.append(["n_upper", origin, up])
		var light := elbow + Vector2(1, 0.05).normalized() * (fore + 2.0)
		# The shot leaves a little in front of the fist.
		return {"items": items, "tip": light + Vector2(7.5, 0.0), "light": light}


## Accessories carried by the near arm (or by a rigid near arm).
func _arm_accessories(v: String) -> Array:
	var out := []
	var acc: Dictionary = data(v).get("accessories", {})
	for name in acc:
		if acc[name].attach in ["n_upper", "n_fore"] or (acc[name].layer == "near_arm"):
			out.append(name)
	return out


func _arm_tip(v: String) -> Array:
	var t: Vector2 = _arm_layout(v, EXTRA_ORIGIN).tip - EXTRA_ORIGIN
	return [snappedf(t.x, 0.5), snappedf(t.y, 0.5)]


func draw_extra(r: Raster, name: String, origin: Vector2, v: String, _angle: float) -> void:
	if name != "buster":
		return
	var c = _cutout(v)
	var lay := _arm_layout(v, origin)
	for it in lay.items:
		c.draw_part(r.img, it[0], it[1], it[2])
	if data(v).has("muzzle"):
		return
	# Charge light at the fist.
	var e: Array = ArmorFxColors.light(v)
	var tip: Vector2 = lay.light
	for k in 3:
		var rr := 3.0 - k
		for dy in range(-3, 4):
			for dx in range(-3, 4):
				if Vector2(dx, dy).length() <= rr:
					Cutout._put(r.img, int(tip.x + dx), int(tip.y + dy), e[k])


## Charge light colours per armor (dark rim, mid, core).
class ArmorFxColors:
	const LIGHT_HUE := {"neutral": 0.52, "brave": 0.76, "boost": 0.3, "defense": 0.09, "ranger": 0.52, "ultimate": 0.78}
	static func light(v: String) -> Array:
		var h: float = LIGHT_HUE.get(v, 0.52)
		return [Color.from_hsv(h, 0.8, 0.7), Color.from_hsv(h, 0.6, 1.0), Color(1, 1, 1)]
