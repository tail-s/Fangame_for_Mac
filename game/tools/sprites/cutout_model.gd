extends RefCounted
## Shared code of the cutout characters (phase 15): a finished standing drawing in
## tools/sprites/art/ is re-posed for every animation frame by the cutout rig
## (cutout.gd). A model script extends this one and brings its constants (CELL, ORIGIN,
## RES, RIG, RIG_SCALE, LAYERS, VARIANTS, ...) and art name (_art_name()).
##   art/<name>.png    standing drawing (texels; the soles on the `ground` row), or
##   art/<name>_parts.png  the same figure drawn part by part (tools/sprites/figures/),
##                     every part on its own canvas side by side ("parts" in the JSON)
##   art/<name>.json   joints     rig joint positions in the drawing
##                     ground     sole row
##                     polys      ordered [[part, outline], ...] (single drawing only);
##                                pixels no outline holds go to the nearest bone
##                     parts      atlas order (part drawing only)
##                     rigid      parts held still against the torso in every frame
##                     accessories  name -> {layer, attach, hinge, move, amount, scale}:
##                                extra parts on a hinge, carried by `attach` ("torso" or a
##                                body part) and swung by the pose's "flow" (cape, coat,
##                                hair) or "wing" (wings) times `amount` radians
##                     head_at    point under the chin the head was drawn at (HUD face)
## Each drawing bakes with its own bone lengths (measured from its joints), and its idle
## frames take the drawing's own pose.

const Raster = preload("res://tools/sprites/raster.gd")
const Cutout = preload("res://tools/sprites/cutout.gd")

const ART := "res://tools/sprites/art/"

var _cut := {}  # variant -> Cutout
var _data := {}  # variant -> json


## Art file stem for a variant (without extension), e.g. "ix_brave".
func _art_name(v: String) -> String:
	return v


func _const(key: String, fallback):
	return get_script().get_script_constant_map().get(key, fallback)


func data(v: String) -> Dictionary:
	if not _data.has(v):
		_data[v] = JSON.parse_string(FileAccess.get_file_as_string(ART + _art_name(v) + ".json"))
	return _data[v]


func _cutout(v: String):
	if _cut.has(v):
		return _cut[v]
	var d := data(v)
	var c := Cutout.new()
	if d.has("parts"):
		var atlas := Image.load_from_file(ProjectSettings.globalize_path(ART + _art_name(v) + "_parts.png"))
		c.setup_parts(atlas, d.parts, d.joints, d.get("accessories", {}))
	else:
		var img := Image.load_from_file(ProjectSettings.globalize_path(ART + _art_name(v) + ".png"))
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
	var s: float = _const("RIG_SCALE", 2.0)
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


## Parts of `layer` for this variant, back to front: accessories marked "behind" first,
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
