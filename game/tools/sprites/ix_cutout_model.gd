extends "res://tools/sprites/cutout_model.gd"
## IX: one finished standing drawing per armor in tools/sprites/art/ (traced from the
## armor design sheet, with IX's own head and the armor's crest pieces), cut into parts
## and posed for every animation frame (cutout_model.gd). Armors differ in shape, not
## just colour: Brave wears a cape, Boost green crystal wings, Defense heavy plates and
## a shield, Ranger a long coat and a rifle held in both hands, Ultimate a fan of
## crystal wings.
##   art/ix_<armor>.png    standing drawing (texels; the soles on the `ground` row)
##   art/ix_<armor>.json   joints     rig joint positions in the drawing
##                         ground     sole row
##                         density    texels per world unit (default 2.0)
##                         polys      ordered [[part, outline], ...]; pixels no outline
##                                    holds go to the nearest bone
##                         rigid      parts held still against the torso in every frame
##                                    (a shield arm, both arms on a rifle)
##                         accessories  name -> {layer, attach, hinge, move, amount}:
##                                    extra parts on a hinge, carried by `attach` ("torso"
##                                    or a body part) and swung by the pose's "flow" (cape,
##                                    coat) or "wing" (wings) times `amount` radians
##                         muzzle     rifle muzzle in the drawing (else the fist)
## Each armor is posed with its own bone lengths (measured from its joints), and its
## idle frames take the drawing's own pose.

const ArmorData = preload("res://scripts/armor/armor_data.gd")

## Pose space of rig.gd / anims.gd per world unit. Not the art density: that comes
## from each drawing's JSON (cutout_model.density()).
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
	return "ix_%s" % v if FileAccess.file_exists(art_path("ix_%s.json" % v)) else "ix_neutral"


# --- weapon arm --------------------------------------------------------------------------

## Buster pose: the upper arm this far (radians) forward from straight down, the
## forearm along FORE_DIR.
const ARM_SWING := 1.25
## Per armor where its drawing needs another swing: Defense's near shoulder joint sits
## inside its big pauldron, higher and further back than the 2x drawing's (ix_spec.gd), and
## its arm is longer, so at 1.25 its shots left 2.1 to 2.8 units from the lines they
## always left on (commit 60af2a7); with the elbow lower they stay within 1 unit of them.
const ARM_SWING_OF := {"defense": 0.85}
const FORE_DIR := Vector2(1, 0.05)
## World units: the charge light sits this far past the hand joint, the shot leaves
## this far in front of the light, and the light's radius.
const LIGHT_AHEAD_UNITS := 1.0
const TIP_AHEAD_UNITS := 3.75
const LIGHT_R_UNITS := 1.5
## Old buster sprite: cell and shoulder origin in world units.
const EXTRA_CELL_UNITS := Vector2(48, 28)
const EXTRA_ORIGIN_UNITS := Vector2(12, 10)

## Rigid arms (Ranger) while shooting: false = the frame sheets' upright rifle arm at
## the shoulder (shots where they always were); true = the rifle stays as each frame
## poses it and the muzzle follows it (moves Ranger's shot lines by up to 9 units: a
## gameplay change). Set by tools/export_rigs.gd --rigid-arm=.
var rigid_follow_pose := false


func weapon() -> String:
	return "buster"


## The near arm held out forward (upper arm slightly down, forearm level), or for an
## armor holding its weapon in both hands, the arm and weapon as drawn with the torso
## upright. Returns [[part, at, dir], ...] relative to the shoulder at `origin`, the
## muzzle and the charge light, all in the drawing's texels.
func _arm_layout(v: String, origin: Vector2) -> Dictionary:
	var c = _cutout(v)
	var d := data(v)
	var k := density(v)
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
		var swing: float = ARM_SWING_OF.get(v, ARM_SWING)
		var up := Vector2(sin(swing), cos(swing))
		var elbow := origin + up * upper
		items.append(["n_fore", elbow, FORE_DIR])
		items.append(["n_upper", origin, up])
		var light := elbow + FORE_DIR.normalized() * (fore + LIGHT_AHEAD_UNITS * k)
		# The shot leaves a little in front of the fist.
		return {"items": items, "tip": light + Vector2(TIP_AHEAD_UNITS * k, 0.0), "light": light}


## Accessories carried by the near arm (or by a rigid near arm).
func _arm_accessories(v: String) -> Array:
	var out := []
	var acc: Dictionary = data(v).get("accessories", {})
	for name in acc:
		if acc[name].attach in ["n_upper", "n_fore"] or (acc[name].layer == "near_arm"):
			out.append(name)
	return out


func _has_light(v: String) -> bool:
	var d := data(v)
	return not (d.get("rigid", []) as Array).has("n_upper") and not d.has("muzzle")


func weapon_tip(v: String) -> Vector2:
	return _arm_layout(v, Vector2.ZERO).tip


## Rigid arms (Ranger): the rifle's muzzle as the frame carries it, i.e. the drawing's
## muzzle point moved with the torso.
func weapon_tip_posed(v: String, j: Dictionary) -> Vector2:
	var d := data(v)
	var rigid: Array = d.get("rigid", [])
	if not rigid.has("n_upper"):
		return super(v, j)
	var c = _cutout(v)
	var m: Vector2 = _v2(d.muzzle) if d.has("muzzle") else c.joints.n_hand
	var xf := _xf("torso", j, c, rigid)
	return xf[1] + (m - xf[0]).rotated(xf[2])


## Buster arm for the rig. Ranger holds its rifle in both hands (rigid arms): while it
## shoots, the frame sheets swapped the posed near arm and rifle for the same parts as
## drawn with the torso upright at the frame's shoulder, so the shot leaves the drawn
## barrel. With `rigid_follow_pose` nothing is swapped (empty: the rifle stays as each
## frame poses it, and the exporter moves the muzzle with it).
func arm_rig(v: String) -> Dictionary:
	var rigid_arm := (data(v).get("rigid", []) as Array).has("n_upper")
	if rigid_arm and rigid_follow_pose:
		return {}
	var c = _cutout(v)
	var lay := _arm_layout(v, Vector2.ZERO)
	var parts := []
	for it in lay.items:
		parts.append({"name": it[0], "at": it[1], "rot": c.part_rotation(it[0], it[2])})
	if _has_light(v):
		# The light image's pivot is the corner of its centre texel (see _light_image).
		parts.append({"name": "light", "at": lay.light - Vector2(0.5, 0.5), "rot": 0.0})
	return {"parts": parts, "keep": []}


func extra_parts(v: String) -> Array:
	if not _has_light(v):
		return []
	var img := _light_image(v)
	var c := float(img.get_width() / 2)
	return [{"name": "light", "img": img, "pivot": Vector2(c, c)}]


## Charge light at the fist: three concentric discs (dark rim, mid, core) of radius
## LIGHT_R_UNITS, 2/3 and 1/3 of it. At 2 texels per unit these are the hard pixel
## discs of the old sprite; denser art gets a one-texel soft edge.
func _light_image(v: String) -> Image:
	var k := density(v)
	var e: Array = ArmorFxColors.light(v)
	var big_r := LIGHT_R_UNITS * k
	var half := int(ceil(big_r))
	var img := Image.create(half * 2 + 1, half * 2 + 1, false, Image.FORMAT_RGBA8)
	var soft := k > 2.5
	for y in img.get_height():
		for x in img.get_width():
			var dist := Vector2(x - half, y - half).length()
			var col := Color(0, 0, 0, 0)
			for i in 3:
				var rr := big_r * (3 - i) / 3.0
				var cover := clampf(rr + 0.5 - dist, 0.0, 1.0) if soft else (1.0 if dist <= rr else 0.0)
				if cover <= 0.0:
					continue
				var ring: Color = e[i]
				col = Color(ring, cover) if col.a <= 0.0 else Color(col.lerp(ring, cover), maxf(col.a, cover))
			img.set_pixel(x, y, col)
	return img


# --- old frame-sheet bake (comparisons only) ----------------------------------------------

func extras() -> Array:
	var cell := Vector2i(EXTRA_CELL_UNITS * pose_scale())
	var origin := EXTRA_ORIGIN_UNITS * pose_scale()
	var tips := {}
	for v in VARIANTS:
		tips[v] = _arm_tip(v)
	return [{"name": "buster", "cell": cell, "origin": origin, "tip": tips["neutral"], "tips": tips}]


## Muzzle from the shoulder in pose-space texels, snapped to half a texel.
func _arm_tip(v: String) -> Array:
	var t: Vector2 = weapon_tip(v) * (pose_scale() / density(v))
	return [snappedf(t.x, 0.5), snappedf(t.y, 0.5)]


func draw_extra(r: Raster, name: String, origin: Vector2, v: String, _angle: float) -> void:
	if name != "buster" or not can_bake(v):
		return
	var c = _cutout(v)
	var lay := _arm_layout(v, origin)
	for it in lay.items:
		c.draw_part(r.img, it[0], it[1], it[2])
	if not _has_light(v):
		return
	var light := _light_image(v)
	var half := light.get_width() / 2
	var tip: Vector2 = lay.light
	for y in light.get_height():
		for x in light.get_width():
			var col := light.get_pixel(x, y)
			if col.a > 0.0:
				Cutout._put(r.img, int(tip.x) + x - half, int(tip.y) + y - half, col)


## Charge light colours per armor (dark rim, mid, core).
class ArmorFxColors:
	const LIGHT_HUE := {"neutral": 0.52, "brave": 0.76, "boost": 0.3, "defense": 0.09, "ranger": 0.52, "ultimate": 0.78}
	static func light(v: String) -> Array:
		var h: float = LIGHT_HUE.get(v, 0.52)
		return [Color.from_hsv(h, 0.8, 0.7), Color.from_hsv(h, 0.6, 1.0), Color(1, 1, 1)]
