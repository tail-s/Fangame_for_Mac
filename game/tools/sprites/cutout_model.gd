extends RefCounted
## Shared code of the cutout characters: a finished standing drawing in
## tools/sprites/art/ is cut into parts (cutout.gd) and those parts are posed for every
## animation frame. Since phase 17 the game poses them itself at run time:
## tools/export_rigs.gd asks this model where every part sits in every frame
## (rig_parts / variant_joints / art_joints / part_xform / arm_rig) and writes the
## transforms; the old frame-sheet bake (draw / draw_extra) is kept for comparisons.
## A model script extends this one and brings its constants (RIG, RIG_SCALE, LAYERS,
## VARIANTS, ...) and art name (_art_name()).
##   art/<name>.png    standing drawing (texels; the soles on the `ground` row), or
##   art/<name>_parts.png  the same figure drawn part by part (tools/sprites/figures/),
##                     every part on its own canvas side by side ("parts" in the JSON)
##   art/<name>.json   joints     rig joint positions in the drawing
##                     ground     sole row
##                     density    texels of the drawing per world unit (default 2.0)
##                     polys      ordered [[part, outline], ...] (single drawing only);
##                                pixels no outline holds go to the nearest bone
##                     parts      atlas order (part drawing only)
##                     rigid      parts held still against the torso in every frame
##                     accessories  name -> {layer, attach, hinge, move, amount, scale}:
##                                extra parts on a hinge, carried by `attach` ("torso" or a
##                                body part) and swung by the pose's "flow" (cape, coat,
##                                hair) or "wing" (wings) times `amount` radians
##                     head_at    point under the chin the head was drawn at (HUD face)
##                     face       optional HUD face window [x, y, w, h] instead of the
##                                one placed from head_at
## Each drawing is posed with its own bone lengths (measured from its joints), and its
## idle frames take the drawing's own pose.
##
## Three spaces, so nothing here assumes 2 texels per unit:
##   world units   what the game sees; the feet origin is (0, 0)
##   pose space    rig.gd / anims.gd, RIG_SCALE (2) per world unit; pose root offsets
##                 are written in it, which is why RIG_SCALE must stay 2
##   art texels    the drawing, density(v) per world unit
## Lengths below that used to be texel literals are constants in world units (*_UNITS)
## and are multiplied by the density where a drawing is touched.

const Raster = preload("res://tools/sprites/raster.gd")
const Cutout = preload("res://tools/sprites/cutout.gd")
const Rig = preload("res://tools/sprites/rig.gd")
const Anims = preload("res://tools/sprites/anims.gd")

const ART := "res://tools/sprites/art/"
## Old frame-sheet cell and the feet origin inside it, in world units (room above and
## around the body for the enlarged wings).
const CELL_UNITS := Vector2(72, 64)
const ORIGIN_UNITS := Vector2(36, 60)
## HUD face window in world units: its size, and its top-left corner from "head_at".
const FACE_UNITS := Vector2(17, 15)
const FACE_AT := Vector2(-11, -12.5)

## Directory the drawings are read from (ART unless a tool points elsewhere, e.g.
## tools/export_rigs.gd --art=/abs/dir for drawings not in the repo yet).
var art_dir := ART
var _cut := {}  # variant -> Cutout
var _data := {}  # variant -> json
var _warned := {}


## Art file stem for a variant (without extension), e.g. "ix_brave".
func _art_name(v: String) -> String:
	return v


## Path of an art file in art_dir, absolute (Image.load_from_file needs one).
func art_path(file: String) -> String:
	return ProjectSettings.globalize_path(art_dir.path_join(file))


func _const(key: String, fallback):
	return get_script().get_script_constant_map().get(key, fallback)


func data(v: String) -> Dictionary:
	if not _data.has(v):
		_data[v] = JSON.parse_string(FileAccess.get_file_as_string(art_path(_art_name(v) + ".json")))
	return _data[v]


## Texels of the variant's drawing per world unit.
func density(v: String) -> float:
	return float(data(v).get("density", 2.0))


## Pose-space units per world unit (rig.gd output scale).
func pose_scale() -> float:
	return float(_const("RIG_SCALE", 2.0))


## Old frame-sheet cell size and feet origin in pose-space texels.
func cell() -> Vector2i:
	return Vector2i(CELL_UNITS * pose_scale())


func origin() -> Vector2:
	return ORIGIN_UNITS * pose_scale()


func _cutout(v: String):
	if _cut.has(v):
		return _cut[v]
	var d := data(v)
	var c := Cutout.new()
	if d.has("parts"):
		var atlas := Image.load_from_file(art_path(_art_name(v) + "_parts.png"))
		c.setup_parts(atlas, d.parts, d.joints, d.get("accessories", {}))
	else:
		var img := Image.load_from_file(art_path(_art_name(v) + ".png"))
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


## Old frame sheets: top-left of the HUD face window on the head layer relative to
## the neck joint, in pose-space texels. "head_at" in the drawing's JSON is the point
## under the chin the head was pasted at (the heads are drawn on their own).
func face_offset(v: String) -> Vector2:
	var d := data(v)
	var neck := _v2(d.joints.neck)
	return (_v2(d.get("head_at", d.joints.neck)) - neck) * (pose_scale() / density(v)) + FACE_AT * pose_scale()


## HUD face window on the drawing (art texels): FACE_UNITS around the head, placed
## from "head_at". A drawing whose head needs another framing can give the window
## itself as "face": [x, y, w, h] (keep the 17 : 15 shape of the badge).
func face_rect(v: String) -> Rect2i:
	var d := data(v)
	var k := density(v)
	if d.has("face"):
		var f: Array = d.face
		return Rect2i(int(round(f[0])), int(round(f[1])), int(round(f[2])), int(round(f[3])))
	var at := (_v2(d.get("head_at", d.joints.neck)) + FACE_AT * k).round()
	return Rect2i(Vector2i(at), Vector2i((FACE_UNITS * k).round()))


## The 55 poses and the animation table, with a model's POSE_OVERRIDE applied (a
## drawing's own standing pose for one animation). `consts` is the model's constant map.
static func poses(consts: Dictionary) -> Dictionary:
	var built := Anims.build()
	var frames: Array = built.frames
	var override: Dictionary = consts.get("POSE_OVERRIDE", {})
	for anim in override:
		if not built.anims.has(anim):
			continue
		for fi in built.anims[anim].frames:
			var pose: Dictionary = frames[fi].duplicate()
			var o: Dictionary = override[anim]
			for k in o:
				pose[k] = o[k]
			if o.has("nh"):
				pose.erase("na")
			if o.has("fh"):
				pose.erase("fa")
			frames[fi] = pose
	return built


## Bone lengths and offsets measured on the drawing (rig units = world units, i.e. art
## texels / density), plus the drawing's own standing pose for the idle frames.
func variant_rig(v: String) -> Dictionary:
	var d := data(v)
	var j: Dictionary = d.joints
	var s := density(v)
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


## Joints of every frame for this variant, in pose space round `origin`: the shared
## poses on the variant's own bone lengths, the idle frames (`idle_frames`: frame
## indices) taking the drawing's standing pose instead of planted IK feet.
func variant_joints(v: String, frames: Array, idle_frames: Array, origin: Vector2) -> Array:
	var vr := variant_rig(v)
	var vrig := Rig.new()
	vrig.configure(self)
	for k in vr.rig:
		vrig.set(k, vr.rig[k])
	var list := []
	for fi in frames.size():
		var pose: Dictionary = frames[fi]
		if fi in idle_frames:
			pose = pose.duplicate()
			pose.erase("na")
			pose.erase("fa")
			for k in vr.idle:
				pose[k] = vr.idle[k]
		list.append(vrig.joints(pose, origin))
	return list


## Pose-space joints (round the feet origin, see variant_joints with origin ZERO) in
## the variant's art texels: positions times density / pose scale, angles untouched.
func art_joints(j: Dictionary, v: String) -> Dictionary:
	var k := density(v) / pose_scale()
	var out := {}
	for key in j:
		var value = j[key]
		out[key] = value * k if (typeof(value) == TYPE_VECTOR2 and key != "up") else value
	return out


## Source -> frame transform of the torso (or of a body part): [source origin, frame
## origin, rotation]. Frame joints `j` and the drawing must be in the same scale.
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


## Where a part goes in a frame: [position of its pivot, direction of pivot -> child].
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


# --- runtime rig (tools/export_rigs.gd) ---------------------------------------------------

## Every part of the variant in draw order, back to front: [[name, layer], ...] (the
## order the frame sheets were composed in: LAYERS, then _layer_parts inside each).
func rig_parts(v: String) -> Array:
	var out := []
	for layer in _const("LAYERS", []):
		for name in _layer_parts(layer, v):
			out.append([name, layer])
	return out


## Transform of `part` for frame joints `j` in art texels (see art_joints):
## [pivot position from the feet origin, rotation from the drawing's rest, scale].
func part_xform(part: String, j: Dictionary, v: String) -> Array:
	var c = _cutout(v)
	var d := data(v)
	var at_dir := _place(part, j, c, d)
	var acc: Dictionary = d.get("accessories", {})
	var sc: float = float(acc[part].get("scale", 1.0)) if acc.has(part) else 1.0
	return [at_dir[0], c.part_rotation(part, at_dir[1]), sc]


## Name of the weapon the near arm holds out ("buster" / "saber" / "pistol"), "" if none.
func weapon() -> String:
	return ""


## The weapon arm at aim angle 0, in art texels from the near shoulder:
##   {"parts": [{"name", "at", "rot"}, ...]  drawn in this order, turned rigidly about
##                                          the shoulder by the aim / swing angle
##    "keep": [names]                       near-arm parts that stay as the frame posed them}
## Empty when nothing is re-posed (no weapon arm; the weapon stays as each frame
## poses it and the muzzle follows weapon_tip_posed()).
func arm_rig(_v: String) -> Dictionary:
	return {}


## Where a shot leaves (or the blade ends) at aim angle 0, in art texels from the near
## shoulder.
func weapon_tip(_v: String) -> Vector2:
	return Vector2.ZERO


## The same tip where the frame itself leaves the weapon (no weapon arm: nothing is
## re-posed), in art texels from the feet origin, for frame joints `j` (art_joints).
func weapon_tip_posed(v: String, j: Dictionary) -> Vector2:
	return j.n_shoulder + weapon_tip(v)


## Parts that are not in the drawing and only show with the weapon arm (a blade, the
## buster's charge light): [{"name", "img": Image, "pivot": Vector2}, ...] at the
## drawing's density.
func extra_parts(_v: String) -> Array:
	return []


## Small frame strips shipped beside the rig: [{"name", "img", "cell", "origin",
## "frames", "density"}, ...].
func strips() -> Array:
	return []


## Draws shapes written in pose-space texels (2 per world unit, the scale raster.gd's
## 1 texel outlines and bevels were made for) at `k` texels per world unit, keeping
## those line widths true to scale: the shapes are rasterised n x n times at the old
## resolution with sub-texel shifts and interleaved, then averaged down to `k`.
## `painter(r: Raster, shift: Vector2)` draws into `r` with every point moved by
## `shift` and finishes it; `size` is the canvas in pose-space texels. At k = 2 the
## result is the plain raster, pixel for pixel. A pose-space point p lands on
## p * k / pose_scale().
func render_scaled(painter: Callable, size: Vector2i, k: float) -> Image:
	var s := pose_scale()
	if is_equal_approx(k, s):
		var r := Raster.new(size.x, size.y)
		painter.call(r, Vector2.ZERO)
		return r.img
	# Twice the samples the target needs, so edges come out anti-aliased.
	var n := maxi(int(ceil(k / s * 2.0)), 1)
	var hi := Image.create(size.x * n, size.y * n, false, Image.FORMAT_RGBA8)
	for sy in n:
		for sx in n:
			var r := Raster.new(size.x, size.y)
			painter.call(r, Vector2(0.5 - (sx + 0.5) / n, 0.5 - (sy + 0.5) / n))
			for y in size.y:
				for x in size.x:
					hi.set_pixel(x * n + sx, y * n + sy, r.img.get_pixel(x, y))
	return area_resample(hi, k / (s * n))


## Shrinks `src` by `scale` (<= 1) with an area average over premultiplied alpha, so
## edges blend to transparent without dark or light fringes.
static func area_resample(src: Image, scale: float) -> Image:
	var w := maxi(int(ceil(src.get_width() * scale)), 1)
	var h := maxi(int(ceil(src.get_height() * scale)), 1)
	var out := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var inv := 1.0 / scale
	for y in h:
		var y0 := y * inv
		var y1 := minf((y + 1) * inv, src.get_height())
		for x in w:
			var x0 := x * inv
			var x1 := minf((x + 1) * inv, src.get_width())
			var acc := Vector3.ZERO
			var alpha := 0.0
			var area := 0.0
			for sy in range(int(floor(y0)), int(ceil(y1))):
				var hy := minf(sy + 1.0, y1) - maxf(float(sy), y0)
				for sx in range(int(floor(x0)), int(ceil(x1))):
					var wgt := (minf(sx + 1.0, x1) - maxf(float(sx), x0)) * hy
					if wgt <= 0.0:
						continue
					var c := src.get_pixel(sx, sy)
					acc += Vector3(c.r, c.g, c.b) * c.a * wgt
					alpha += c.a * wgt
					area += wgt
			if alpha > 0.0 and area > 0.0:
				out.set_pixel(x, y, Color(acc.x / alpha, acc.y / alpha, acc.z / alpha, alpha / (inv * inv)))
	return out


# --- old frame-sheet bake (comparisons only) ----------------------------------------------

## True when the old frame-sheet path can draw this variant: it copies art texels
## straight into pose-space cells, so the drawing must be at the pose scale.
func can_bake(v: String) -> bool:
	if is_equal_approx(density(v), pose_scale()):
		return true
	if not _warned.has(v):
		_warned[v] = true
		push_warning("%s is drawn at %.2f texels per unit: frame sheets only bake art at %.1f (use tools/export_rigs.gd)"
				% [_art_name(v), density(v), pose_scale()])
	return false


func draw(r: Raster, j: Dictionary, layer: String, variant: String) -> void:
	if not can_bake(variant):
		return
	var c = _cutout(variant)
	var d := data(variant)
	var acc: Dictionary = d.get("accessories", {})
	for part in _layer_parts(layer, variant):
		var at_dir := _place(part, j, c, d)
		var sc: float = float(acc[part].get("scale", 1.0)) if acc.has(part) else 1.0
		c.draw_part(r.img, part, at_dir[0], at_dir[1], sc)
