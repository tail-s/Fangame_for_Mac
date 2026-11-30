extends "res://tools/sprites/cutout_model.gd"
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

const ArmorData = preload("res://scripts/armor/armor_data.gd")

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


## Each armor has its own drawing; armors without one use the neutral drawing.
func _art_name(v: String) -> String:
	return "ix_%s" % v if FileAccess.file_exists(ART + "ix_%s.json" % v) else "ix_neutral"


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
