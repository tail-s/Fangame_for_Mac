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


## Animations that happen on the floor (base and shooting stances). The lying and
## sitting ones (REST_ANIMS) rest on whatever part is lowest; in the others the feet
## stand on it.
const GROUND_ANIMS := ["idle", "run_start", "run", "land", "crouch", "dash", "dash_start", "dash_end", "victory",
		"warp_in", "crouch_slash", "slash1", "slash2", "slash3", "slash_dash", "down", "down_wall", "getup",
		"idle_shoot", "run_start_shoot", "run_shoot", "land_shoot", "crouch_shoot", "dash_shoot", "dash_start_shoot",
		"dash_end_shoot"]
const REST_ANIMS := ["down", "down_wall", "getup"]
## An IK ankle target this close to anims.gd ANKLE_Y (world units) is a foot standing on
## the floor.
const PLANTED_EPS := 0.05
## World units: settle() puts a standing foot's lowest drawn point this far below the
## floor line (the soles' bottom row overlaps the line), and turns an accessory clear of
## the floor once it reaches more than CLEAR_OVER below it.
const SOLE_SINK := 0.0
const CLEAR_OVER := 0.3
## Degrees an accessory turns at most to clear the floor (any way round: big wings under a
## lying body swing up towards the sky), and how far it may fold in (scale about its
## hinge) where no turn does.
const MAX_CLEAR_TURN := 180
const MIN_FOLD := 0.3
const FOLD_STEP := 0.05
## Radians a cleared accessory turns at most between neighbouring frames of a play order
## (settle()'s `chains`), and the most its fold grows or shrinks between them (ratio).
const CLEAR_STEP := 1.0
## The same between two frames that both stand or kneel (not REST_ANIMS lying frames):
## the junctions of everyday play (land, dash, slash, crouch) stay this smooth.
const STAND_STEP := 0.5
## The same from a piece laid in a lying frame to the next lying or sitting frame.
const REST_STEP := 2.0
const FOLD_RATIO := 1.25
## Share of each idle frame's own floor correction kept on top of the frames' mean (see
## settle()).
const IDLE_HOLD := 0.6
## World units a standing foot may stay above the floor before the frame comes down.
const REACH_EPS := 0.1


## The joints of every frame put on the floor (phase 17 polish; the shared poses were
## made on the old 2x figures, whose boots were smaller and drawn from the ankle):
##   a foot standing on the floor (an IK ankle target on anims.gd ANKLE_Y, or a
##   drawing's own standing pose in the idle frames) has its ankle moved up or down,
##   the knee following on its own side (two-bone IK from the hip), until the lowest
##   drawn texel of that leg (boot or thigh: a kneeling knee) is on the floor line; the
##   drawn boot turns with the shin (no ankle joint), so where it touches depends on
##   the pose and the armor;
##   in the idle frames (the drawing's breathing moves the whole figure, feet too) each
##   foot moves by the mean of what the frames need plus IDLE_HOLD of the frame's own
##   difference from it: the soles stay within about a pixel of the floor while the
##   ankle (which the recoveries step from) keeps to one height within a few tenths;
##   a lying or sitting frame (REST_ANIMS with no standing foot) moves as a whole until
##   its lowest body part rests on the floor;
##   in a frame on the floor, an accessory that reaches below it clears it: a swinging
##   one (cape, coat, wings: it has a "move") turns about its hinge, the turn that keeps
##   it nearest to where it pointed in the frame played before (`chains`), else the
##   least turn; a held one (Defense's shield) is lifted straight up;
##   along every play order in `chains` a swinging accessory then turns at most
##   CLEAR_STEP and folds by at most FOLD_RATIO between neighbouring frames: the frames
##   next to a cleared one take part of its turn (staying clear of the floor), so a
##   piece swung away for a lying frame swings back over the getup, not in one frame.
## `frames`: the poses (rig.gd keys), `ground`: per frame true when it is on the floor,
## `rest`: per frame true when it lies or sits (REST_ANIMS), `chains`: frame indices in
## the order they play (an animation, or knockback -> down -> getup -> idle). Returns
## new joints.
func settle(v: String, joints: Array, frames: Array, idle_frames: Array, ground: Array, rest: Array,
		chains := []) -> Array:
	# The frame played before each frame (the first play order that names it).
	var before := {}
	for chain in chains:
		for i in range(1, chain.size()):
			if not before.has(chain[i]) and chain[i - 1] != chain[i]:
				before[chain[i]] = chain[i - 1]
	# One shift per foot over the idle frames (pose units, + down).
	var idle_shift := {}
	for side in ["n", "f"]:
		var need := {}
		var sum := 0.0
		for fi in idle_frames:
			var probe: Dictionary = (joints[fi] as Dictionary).duplicate()
			var was: float = (probe[side + "_ankle"] as Vector2).y
			_stand(v, probe, side)
			need[fi] = (probe[side + "_ankle"] as Vector2).y - was
			sum += need[fi]
		var mean := sum / maxf(1.0, idle_frames.size())
		for fi in idle_frames:
			idle_shift[[side, fi]] = mean + (need[fi] - mean) * IDLE_HOLD
	var out := []
	for fi in joints.size():
		var j: Dictionary = joints[fi].duplicate()
		# Where each swinging piece pointed in the frame played before (once settled).
		var near := {}
		if before.has(fi) and int(before[fi]) < fi:
			near = _accessory_turns(v, out[before[fi]])
		if ground[fi] and fi in idle_frames:
			for side in ["n", "f"]:
				_reach(j, side, (j[side + "_ankle"] as Vector2) + Vector2(0.0, idle_shift[[side, fi]]))
			_clear_floor(v, j, true, near)
		elif ground[fi]:
			var pose: Dictionary = frames[fi]
			var planted := []
			for side in ["n", "f"]:
				var key: String = side + "a"
				if fi in idle_frames or pose.has("idle") \
						or (pose.has(key) and absf((pose[key] as Vector2).y - Anims.ANKLE_Y) < PLANTED_EPS):
					planted.append(side)
			if rest[fi] and planted.is_empty():
				_rest_on_floor(v, j)
			for side in ["n", "f"]:
				# A standing foot goes onto the floor; a lifted one (a step, a kneel) only
				# comes up out of it.
				if planted.has(side) or lowest_of(v, j, [side + "_thigh", side + "_boot"]) > SOLE_SINK:
					_stand(v, j, side)
			# A standing leg too short for the pose's hip (the run's pelvis bob) leaves its
			# foot in the air: the whole frame comes down onto it, the legs stand again.
			var short := 0.0
			for side in planted:
				short = maxf(short, SOLE_SINK - lowest_of(v, j, [side + "_thigh", side + "_boot"]))
			if short > REACH_EPS:
				var shift := Vector2(0.0, short * pose_scale())
				for key in j:
					if typeof(j[key]) == TYPE_VECTOR2 and key != "up":
						j[key] = (j[key] as Vector2) + shift
				for side in ["n", "f"]:
					if planted.has(side) or lowest_of(v, j, [side + "_thigh", side + "_boot"]) > SOLE_SINK:
						_stand(v, j, side)
			# A kneeling knee the ankle cannot lift (a hip too low for the pose's knee,
			# Defense's crouch slash): the whole frame comes up off it.
			if not (rest[fi] and planted.is_empty()):
				var sink := -INF
				for side in ["n", "f"]:
					sink = maxf(sink, lowest_of(v, j, [side + "_thigh", side + "_boot"]) - SOLE_SINK)
				if sink > REACH_EPS:
					_shift(j, Vector2(0.0, -sink * pose_scale()))
					for side in ["n", "f"]:
						if planted.has(side) or lowest_of(v, j, [side + "_thigh", side + "_boot"]) > SOLE_SINK:
							_stand(v, j, side)
				_clear_arms(v, j, near)
			_clear_floor(v, j, not (rest[fi] and planted.is_empty()), near, rest[fi] and planted.is_empty())
		out.append(j)
	_ease_clears(v, out, ground, idle_frames, chains, rest)
	return out


## Moves every joint of a frame by `by` (pose units).
static func _shift(j: Dictionary, by: Vector2) -> void:
	for key in j:
		if typeof(j[key]) == TYPE_VECTOR2 and key != "up":
			j[key] = (j[key] as Vector2) + by


## An arm that reaches more than CLEAR_OVER into the floor in a standing or kneeling
## frame (a crouch slash's low sweep on a figure that has no blade to drive along it)
## turns about its shoulder (whole degrees, up to 150 either way): of the turns that
## clear it, the one that leaves the upper arm nearest to `near`[<side>_upper] (its
## world turn in the frame played before) or else the least.
func _clear_arms(v: String, j: Dictionary, near := {}) -> void:
	for side in ["n", "f"]:
		var parts := [side + "_upper", side + "_fore"]
		if lowest_of(v, j, parts) <= CLEAR_OVER:
			continue
		var sh: Vector2 = j[side + "_shoulder"]
		var elbow: Vector2 = j[side + "_elbow"]
		var hand: Vector2 = j[side + "_hand"]
		var rot0: float = part_xform(side + "_upper", art_joints(j, v), v)[1]
		var aim: float = wrapf(float(near.get(side + "_upper", rot0)) - rot0, -PI, PI)
		var lowest := [INF, 0.0]
		var best := [INF, 0.0]
		for step in range(-150, 151):
			var turn: float = deg_to_rad(step)
			j[side + "_elbow"] = sh + (elbow - sh).rotated(turn)
			j[side + "_hand"] = sh + (hand - sh).rotated(turn)
			var low := lowest_of(v, j, parts)
			if low < lowest[0]:
				lowest = [low, turn]
			if low <= SOLE_SINK:
				var cost := absf(wrapf(turn - aim, -PI, PI))
				if cost < best[0]:
					best = [cost, turn]
		if best[0] == INF:
			best = lowest
		j[side + "_elbow"] = sh + (elbow - sh).rotated(best[1])
		j[side + "_hand"] = sh + (hand - sh).rotated(best[1])
		# Limb angles are forward of down: turning the arm by t takes t off.
		if j.has(side + "_fore_angle"):
			j[side + "_fore_angle"] = float(j[side + "_fore_angle"]) - float(best[1])


## World turn (rotation from the drawing's rest, radians) of every swinging accessory
## and of both upper arms in pose-space joints j.
func _accessory_turns(v: String, j: Dictionary) -> Dictionary:
	var acc: Dictionary = data(v).get("accessories", {})
	var ja := art_joints(j, v)
	var out := {}
	for name in acc:
		if String(acc[name].get("move", "")) != "":
			out[name] = float(part_xform(name, ja, v)[1])
	for name in ["n_upper", "f_upper"]:
		out[name] = float(part_xform(name, ja, v)[1])
	return out


## Spreads the floor clearing of swinging accessories over their neighbours along the
## play orders: where a piece turns more than CLEAR_STEP (or folds more than FOLD_RATIO)
## between two frames and one of them was cleared, the other (not an idle frame) takes
## part of the turn (fold), as long as it stays clear of the floor where it is on it.
## A few passes both ways; whatever is left is the least the floor allows.
func _ease_clears(v: String, out: Array, ground: Array, idle_frames: Array, chains: Array, rest := []) -> void:
	var acc: Dictionary = data(v).get("accessories", {})
	var names := []
	for name in acc:
		if String(acc[name].get("move", "")) != "":
			names.append(name)
	if names.is_empty():
		return
	for _pass in 6:
		var changed := false
		for chain in chains:
			for dir in [1, -1]:
				var order: Array = chain if dir == 1 else chain.duplicate()
				if dir == -1:
					order.reverse()
				for i in range(1, order.size()):
					var a: int = order[i - 1]
					var b: int = order[i]
					if a == b or idle_frames.has(b):
						continue
					var step := CLEAR_STEP
					var both_rest := false
					if a < rest.size() and b < rest.size():
						both_rest = rest[a] and rest[b]
						if not (rest[a] or rest[b]):
							step = STAND_STEP
					for name in names:
						# A piece _lying_aim laid in a lying frame stays there: the fall into
						# it (knockback, in the air) turns towards it instead, and the next
						# lying or sitting frame (the body itself turns over) follows it by
						# up to REST_STEP.
						if (out[b].get("laid", {}) as Dictionary).has(name):
							continue
						var at := step
						if both_rest and (out[a].get("laid", {}) as Dictionary).has(name):
							at = REST_STEP
						if _ease_one(v, out, ground, a, b, name, at):
							changed = true
		if not changed:
			break


## Frame b's piece `name` brought within CLEAR_STEP / FOLD_RATIO of frame a's, where one
## of the two was cleared. Returns whether b changed.
func _ease_one(v: String, out: Array, ground: Array, a: int, b: int, name: String, step := CLEAR_STEP) -> bool:
	var ja: Dictionary = out[a]
	var jb: Dictionary = out[b]
	var cleared := func(j: Dictionary) -> bool:
		return absf(float((j.get("clear", {}) as Dictionary).get(name, 0.0))) > 0.0001 \
				or absf(float((j.get("fold", {}) as Dictionary).get(name, 1.0)) - 1.0) > 0.0001
	if not (cleared.call(ja) or cleared.call(jb)):
		return false
	var rot_a: float = part_xform(name, art_joints(ja, v), v)[1]
	var rot_b: float = part_xform(name, art_joints(jb, v), v)[1]
	var fold_a := float((ja.get("fold", {}) as Dictionary).get(name, 1.0))
	var fold_b := float((jb.get("fold", {}) as Dictionary).get(name, 1.0))
	var d := wrapf(rot_b - rot_a, -PI, PI)
	var want_turn := 0.0
	if absf(d) > step + 0.001:
		want_turn = (signf(d) * step) - d
	var want_fold := fold_b
	if fold_b > fold_a * FOLD_RATIO:
		want_fold = fold_a * FOLD_RATIO
	elif fold_b < fold_a / FOLD_RATIO:
		want_fold = fold_a / FOLD_RATIO
	want_fold = minf(want_fold, 1.0)
	if absf(want_turn) < 0.0001 and absf(want_fold - fold_b) < 0.0001:
		return false
	var t: Dictionary = jb.duplicate()
	var clear: Dictionary = (t.get("clear", {}) as Dictionary).duplicate()
	var folds: Dictionary = (t.get("fold", {}) as Dictionary).duplicate()
	clear[name] = float(clear.get(name, 0.0)) + want_turn
	folds[name] = want_fold
	t["clear"] = clear
	t["fold"] = folds
	if ground[b] and lowest_of(v, t, [name]) > CLEAR_OVER:
		# Not clear of the floor that way: take as much of the turn as stays clear.
		var best := -1.0
		for k in range(1, 20):
			var f := k / 20.0
			clear[name] = float((jb.get("clear", {}) as Dictionary).get(name, 0.0)) + want_turn * f
			folds[name] = fold_b + (want_fold - fold_b) * f
			if lowest_of(v, t, [name]) <= CLEAR_OVER:
				best = f
		if best <= 0.0:
			return false
		clear[name] = float((jb.get("clear", {}) as Dictionary).get(name, 0.0)) + want_turn * best
		folds[name] = fold_b + (want_fold - fold_b) * best
	out[b] = t
	return true


## Edge texels (canvas coordinates, texel centres) of every part of a variant's drawing.
var _edges := {}


func _part_edges(v: String) -> Dictionary:
	if _edges.has(v):
		return _edges[v]
	var c = _cutout(v)
	var out := {}
	for name in c.parts:
		var img: Image = c.parts[name].img
		var pts := PackedVector2Array()
		var used := img.get_used_rect()
		for y in range(used.position.y, used.end.y):
			for x in range(used.position.x, used.end.x):
				if img.get_pixel(x, y).a < 0.5:
					continue
				var edge := false
				for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					var q: Vector2i = Vector2i(x, y) + d
					if q.x < 0 or q.y < 0 or q.x >= img.get_width() or q.y >= img.get_height() or img.get_pixel(q.x, q.y).a < 0.5:
						edge = true
						break
				if edge:
					pts.append(Vector2(x + 0.5, y + 0.5))
		out[name] = pts
	_edges[v] = out
	return out


## Lowest drawn point (world units, + = below the floor) of `parts` for pose-space joints j.
func lowest_of(v: String, j: Dictionary, parts: Array) -> float:
	var edges := _part_edges(v)
	var c = _cutout(v)
	var k := density(v)
	var ja := art_joints(j, v)
	var low := -INF
	for name in parts:
		if not edges.has(name) or (edges[name] as PackedVector2Array).is_empty():
			continue
		var xf := part_xform(name, ja, v)
		var at: Vector2 = xf[0]
		var rot: float = xf[1]
		var sc: float = xf[2]
		var piv: Vector2 = c.parts[name].pivot
		var half := 0.5 * sc
		for p in edges[name]:
			low = maxf(low, (at + ((p - piv) * sc).rotated(rot)).y + half)
	return low / k


## Every part of the variant that moves with the body: the body parts and the
## accessories that do not swing (pads, a sheath, a shield, a rifle).
func _body_parts(v: String) -> Array:
	var acc: Dictionary = data(v).get("accessories", {})
	var out := []
	for pl in rig_parts(v):
		if not acc.has(pl[0]) or String(acc[pl[0]].get("move", "")) == "":
			out.append(pl[0])
	return out


## Moves the whole frame up or down so its lowest body part is on the floor.
func _rest_on_floor(v: String, j: Dictionary) -> void:
	var low := lowest_of(v, j, _body_parts(v))
	if not is_finite(low):
		return
	var shift := Vector2(0.0, -(low - SOLE_SINK) * pose_scale())
	for key in j:
		if typeof(j[key]) == TYPE_VECTOR2 and key != "up":
			j[key] = (j[key] as Vector2) + shift


## Puts one standing leg's lowest drawn point on the floor: the ankle moves straight up
## or down, the knee stays on its side of hip -> ankle (two-bone IK on the frame's own
## bone lengths). A target out of reach leaves the leg stretched towards it.
func _stand(v: String, j: Dictionary, side: String) -> void:
	var parts := [side + "_thigh", side + "_boot"]
	var hip: Vector2 = j[side + "_hip"]
	var a: float = (j[side + "_knee"] as Vector2).distance_to(hip)
	var b: float = (j[side + "_ankle"] as Vector2).distance_to(j[side + "_knee"])
	var s := pose_scale()
	for it in 8:
		var low := lowest_of(v, j, parts)
		if not is_finite(low):
			return
		var delta := low - SOLE_SINK
		if absf(delta) < 0.01:
			return
		var knee: Vector2 = j[side + "_knee"]
		var ankle: Vector2 = j[side + "_ankle"]
		var bend := signf((ankle - hip).cross(knee - hip))
		if bend == 0.0:
			bend = 1.0
		_reach(j, side, ankle - Vector2(0.0, delta * s), bend, a, b)
	# Where moving the ankle straight up turns the boot's toe or heel further down (a
	# knee bending under a high hip), look round it: the nearest ankle place, up to
	# 3 units off, that puts the leg's lowest point on the floor.
	var low_now := lowest_of(v, j, parts)
	if not is_finite(low_now) or absf(low_now - SOLE_SINK) < REACH_EPS:
		return
	var start: Dictionary = j.duplicate()
	var ankle0: Vector2 = start[side + "_ankle"]
	var knee0: Vector2 = start[side + "_knee"]
	var bend0 := signf((ankle0 - hip).cross(knee0 - hip))
	if bend0 == 0.0:
		bend0 = 1.0
	var best := [absf(low_now - SOLE_SINK) * 10.0, Vector2.ZERO]
	for ix in range(-12, 13):
		for iy in range(-30, 11):
			var off := Vector2(ix * 0.25, iy * 0.1)
			var cost := off.length() * 0.1
			if cost >= best[0]:
				continue
			var t: Dictionary = start.duplicate()
			_reach(t, side, ankle0 + off * s, bend0, a, b)
			cost += absf(lowest_of(v, t, parts) - SOLE_SINK) * 10.0
			if cost < best[0]:
				best = [cost, off]
	for key in start:
		j[key] = start[key]
	_reach(j, side, ankle0 + (best[1] as Vector2) * s, bend0, a, b)


## Two-bone IK for one leg: the ankle onto `target` (pose units) from the hip, the knee
## on side `bend` (0: the side it bends now), bone lengths `a`, `b` (0: the current).
func _reach(j: Dictionary, side: String, target: Vector2, bend := 0.0, a := 0.0, b := 0.0) -> void:
	var hip: Vector2 = j[side + "_hip"]
	var knee: Vector2 = j[side + "_knee"]
	var ankle: Vector2 = j[side + "_ankle"]
	if a <= 0.0:
		a = knee.distance_to(hip)
		b = ankle.distance_to(knee)
	if bend == 0.0:
		bend = signf((ankle - hip).cross(knee - hip))
		if bend == 0.0:
			bend = 1.0
	var to := target - hip
	var d := clampf(to.length(), absf(a - b) + 0.01, a + b - 0.01)
	var base := to.normalized()
	var cos_h := clampf((a * a + d * d - b * b) / (2.0 * a * d), -1.0, 1.0)
	var t := base.rotated(acos(cos_h))
	if signf(base.cross(t)) != bend:
		t = base.rotated(-acos(cos_h))
	var new_knee := hip + t * a
	var new_ankle := hip + base * d
	j[side + "_knee"] = new_knee
	j[side + "_ankle"] = new_ankle
	var sd := (new_ankle - new_knee).normalized()
	j[side + "_shin_angle"] = atan2(sd.x, sd.y)


## Accessories that reach more than CLEAR_OVER below the floor clear it: a swinging one
## turns about its hinge (whole degrees, up to MAX_CLEAR_TURN either way), the turn that
## leaves it nearest to `near`[name] (its world turn in the frame played before, see
## _accessory_turns) or else the least turn, and folds in only where no turn clears it;
## a held one is lifted straight up (`lift_held`: not in a lying frame, which rests on
## them).
func _clear_floor(v: String, j: Dictionary, lift_held := true, near := {}, lying := false) -> void:
	var acc: Dictionary = data(v).get("accessories", {})
	var clear: Dictionary = (j.get("clear", {}) as Dictionary).duplicate()
	var lift: Dictionary = (j.get("lift", {}) as Dictionary).duplicate()
	var folds: Dictionary = (j.get("fold", {}) as Dictionary).duplicate()
	for name in acc:
		var under := lowest_of(v, j, [name])
		# In a lying frame every swinging piece is laid (_lying_aim), on the floor or not,
		# so the frames of one knockdown agree on where it lies.
		var swings := String(acc[name].get("move", "")) != ""
		var lays := lying and swings and String(acc[name].get("attach", "")) != "head"
		if under <= CLEAR_OVER and not lays:
			continue
		if not swings:
			if not lift_held:
				continue
			lift[name] = under - SOLE_SINK
			j["lift"] = lift
			continue
		# Standing and kneeling frames: a small turn, fold and (wings) lift first, so the
		# piece stays near the pose idle and run play it in.
		if lift_held and not lying and _soft_clear(v, j, name, String(acc[name].move) == "wing"):
			clear = (j.get("clear", {}) as Dictionary).duplicate()
			lift = (j.get("lift", {}) as Dictionary).duplicate()
			folds = (j.get("fold", {}) as Dictionary).duplicate()
			continue
		# The clearing turn nearest the frame before (or the least turn); where no turn
		# clears it the piece also folds in, scaled down about its hinge.
		var base := float(clear.get(name, 0.0))
		clear[name] = base
		j["clear"] = clear
		var rot0: float = part_xform(name, art_joints(j, v), v)[1]
		var aim: float = wrapf(float(near.get(name, rot0)) - rot0, -PI, PI)
		if lays:
			# Lying or sitting: the piece lies where it reads as behind the body, not across it (see
			# _lying_aim), rather than nearest the frame before.
			aim = _lying_aim(v, j, name, String(acc[name].move) == "wing", rot0)
		var lowest := [INF, 0.0, 1.0]
		var best := [INF, 0.0, 1.0]
		var fold := 1.0
		# Lying: every fold down to LYING_FOLD is tried, a shorter piece that lies flatter
		# along the floor costing LYING_FOLD_COST radians per unit folded.
		var least_fold := LYING_FOLD if lying else MIN_FOLD
		while fold >= least_fold - 0.001 and (lying or best[0] == INF):
			folds[name] = fold
			j["fold"] = folds
			for step in range(-MAX_CLEAR_TURN, MAX_CLEAR_TURN + 1):
				var turn := deg_to_rad(step)
				clear[name] = base + turn
				j["clear"] = clear
				var low := lowest_of(v, j, [name])
				if low < lowest[0]:
					lowest = [low, turn, fold]
				if low <= SOLE_SINK:
					var cost := absf(wrapf(turn - aim, -PI, PI))
					if lying:
						cost += (1.0 - fold) * LYING_FOLD_COST
					if cost < best[0]:
						best = [cost, turn, fold]
			fold -= FOLD_STEP
		if best[0] == INF and lying:
			# Nothing clears it down to LYING_FOLD: the old way, folding further.
			while fold >= MIN_FOLD - 0.001 and best[0] == INF:
				folds[name] = fold
				j["fold"] = folds
				for step in range(-MAX_CLEAR_TURN, MAX_CLEAR_TURN + 1):
					clear[name] = base + deg_to_rad(step)
					j["clear"] = clear
					var low := lowest_of(v, j, [name])
					if low < lowest[0]:
						lowest = [low, deg_to_rad(step), fold]
					if low <= SOLE_SINK:
						var cost := absf(wrapf(deg_to_rad(step) - aim, -PI, PI))
						if cost < best[0]:
							best = [cost, deg_to_rad(step), fold]
				fold -= FOLD_STEP
		if best[0] == INF:
			best = lowest
		clear[name] = base + float(best[1])
		folds[name] = best[2]
		j["clear"] = clear
		j["fold"] = folds
		if lays:
			var laid: Dictionary = (j.get("laid", {}) as Dictionary).duplicate()
			laid[name] = true
			j["laid"] = laid


## Turn (from the frame's own, radians) that points a swinging piece of a lying frame
## where it reads as lying behind the body: its longest reach (hinge -> farthest texel)
## along the body towards the head and LYING_WING_UP up off it for wings (a fan behind
## the shoulders, not a blade out of the chest), along the body towards the feet for a
## cape or coat (cloth spread on the floor, not a sail standing up behind the hips).
const LYING_WING_UP := 0.5
const LYING_FOLD := 0.6
const LYING_FOLD_COST := 1.5


func _lying_aim(v: String, j: Dictionary, name: String, wing: bool, rot0: float) -> float:
	var pts: PackedVector2Array = _part_edges(v).get(name, PackedVector2Array())
	if pts.is_empty():
		return 0.0
	var piv: Vector2 = _cutout(v).parts[name].pivot
	var tip := piv
	for p in pts:
		if p.distance_squared_to(piv) > tip.distance_squared_to(piv):
			tip = p
	var mass: Vector2 = (tip - piv).rotated(rot0)
	var axis := ((j.neck as Vector2) - (j.pelvis as Vector2)).normalized()
	var want := -axis
	if absf(want.y) > absf(want.x):
		# Sitting up: cloth lies on the floor under the legs, the way it lay under the
		# body a frame before (the rig faces +x, the legs stretch out forward).
		want = Vector2(1.0, 0.15).normalized()
	if wing:
		var a := axis.rotated(LYING_WING_UP)
		var b := axis.rotated(-LYING_WING_UP)
		want = a if a.y < b.y else b
	return wrapf(want.angle() - mass.angle(), -PI, PI)


## Clears a swinging accessory of the floor in a standing or kneeling frame with the
## least visible change: a turn about its hinge, a fold (scale about the hinge) and, for
## wings fanned out behind the back (`can_lift`), a lift, within the first of SOFT_TIERS
## ([turn radians, least fold, lift world units]) that clears it, the mix with the least
## sum of squares of each over the first tier's limits (so no one of them does it all).
## Returns false (j unchanged) where even the last tier does not clear it.
const SOFT_TIERS := [[0.35, 0.8, 3.0], [0.6, 0.7, 4.5], [0.9, 0.6, 6.0]]


func _soft_clear(v: String, j: Dictionary, name: String, can_lift: bool) -> bool:
	var clear: Dictionary = (j.get("clear", {}) as Dictionary).duplicate()
	var folds: Dictionary = (j.get("fold", {}) as Dictionary).duplicate()
	var lift: Dictionary = (j.get("lift", {}) as Dictionary).duplicate()
	var base := float(clear.get(name, 0.0))
	var fold0 := float(folds.get(name, 1.0))
	var lift0 := float(lift.get(name, 0.0))
	var unit: Array = SOFT_TIERS[0]
	var t := j.duplicate()
	var best := [INF, 0.0, 1.0, 0.0]
	for tier in SOFT_TIERS:
		var max_lift: float = float(tier[2]) if can_lift else 0.0
		var steps := int(round(rad_to_deg(float(tier[0]))))
		var fold := 1.0
		while fold >= float(tier[1]) - 0.001:
			folds[name] = fold0 * fold
			t["fold"] = folds
			for step in range(-steps, steps + 1):
				var turn := deg_to_rad(step)
				clear[name] = base + turn
				t["clear"] = clear
				var need := maxf(0.0, lowest_of(v, t, [name]) - SOLE_SINK)
				if need > max_lift + 0.0001:
					continue
				var cost := pow(turn / float(unit[0]), 2) + pow((1.0 - fold) / (1.0 - float(unit[1])), 2) \
						+ pow(need / float(unit[2]), 2)
				if cost < best[0]:
					best = [cost, turn, fold, need]
			fold -= 0.025
		if best[0] < INF:
			break
	if best[0] == INF:
		return false
	clear[name] = base + float(best[1])
	folds[name] = fold0 * float(best[2])
	lift[name] = lift0 + float(best[3])
	j["clear"] = clear
	j["fold"] = folds
	if float(best[3]) > 0.0:
		j["lift"] = lift
	return true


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
		# Turned (a swinging piece) or lifted (a held one) clear of the floor (settle()).
		swing += float((j.get("clear", {}) as Dictionary).get(part, 0.0))
		var lift := float((j.get("lift", {}) as Dictionary).get(part, 0.0)) * float(d.get("density", 2.0))
		return [xf[1] + (p.pivot - xf[0]).rotated(xf[2]) - Vector2(0.0, lift), (p.child - p.pivot).rotated(xf[2] + swing)]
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
	sc *= float((j.get("fold", {}) as Dictionary).get(part, 1.0))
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
