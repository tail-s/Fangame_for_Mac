extends SceneTree
## Headless quality checks of the exported part rigs (art/characters/<id>/rig.json and
## their atlases) of IX (six armors), SABLE and ECHO, measured the way
## scripts/player/sprite_visual.gd places the parts (tools/sprites/rig_metrics.gd):
##   - floor contact: in every animation on the floor, a frame with a standing foot (or a
##     lying / sitting one) has its lowest drawn point within FLOOR_TOL of the floor
##     line, and no frame on the floor sinks more than FLOOR_TOL into it (the run's
##     flight frames, both feet up by design, may be above it);
##   - head box: IX's helmet drawn bare (no fins, horns, crown or antenna) against the
##     design sheet's head box, per armor, at sprite scale (width, height within
##     HEAD_TOL, its centre from the shoulders within HEAD_AT); the shipped head part is
##     that head; the same box in the shipped atlas (head.helmet_rect: size, inside the
##     head part, its edges on drawn texels); SABLE's and ECHO's head boxes as recorded;
##   - head scale: the head part is drawn at its own size in every frame (scale 1);
##   - muzzle: IX's buster muzzle per frame within SPAWN_TOL of master's (60af2a7) spawn
##     line, recorded in MASTER_MUZZLE;
##   - joints: limb joints (elbows, knees) open less than GAP_TOL in every frame;
##   - head.full_rect holds every head texel, full_extras every texel of the pieces worn
##     on the head;
##   - accessory steps: a swinging piece (wings, cape, coat, scarf, ponytail) turns, against
##     the torso, at most ACC_STEP[piece] between neighbouring frames of every animation and
##     at the play junctions of everyday play (JUNCTIONS: landing, dashing, slashing,
##     crouching, warp-in); the knockdown (knockback, down, getup, down_wall), where the
##     body itself turns over and the cloth is laid on the floor, is left out.
## Run: godot --headless --path game -s res://tests/rig_quality_test.gd

const Metrics = preload("res://tools/sprites/rig_metrics.gd")
const Anims = preload("res://tools/sprites/anims.gd")
const Model = preload("res://tools/sprites/cutout_model.gd")
const Heads = preload("res://tools/sprites/trace/heads.gd")
const IxHead = preload("res://tools/sprites/figures/ix_head.gd")

const CAST := {"ix": ["neutral", "brave", "boost", "defense", "ranger", "ultimate"], "sable": ["default"],
		"echo": ["default"]}
## The ground slashes are played by IX in Brave armor and by SABLE only.
const SLASHERS := ["ix:brave", "sable:default"]
const SLASH_ANIMS := ["crouch_slash", "slash1", "slash2", "slash3", "slash_dash"]
const FLOOR_TOL := 0.5
const HEAD_TOL := 0.03
const HEAD_AT := 0.5
const SPAWN_TOL := 2.0
const GAP_TOL := 0.8
const HEAD_SCALE_TOL := 0.01
## Radians, against the torso (see test_accessory_steps). Wings fan out from the back and
## barely move with it; cloth swings with the authored flow (a landing flips a cape up).
const ACC_STEP := {"wings": 0.8, "cape": 1.5, "cape2": 1.5, "cape3": 1.5, "coat": 1.5, "coat2": 1.5,
		"scarf": 1.5, "ponytail": 1.5}
const KNOCKDOWN := ["knockback", "down", "getup", "down_wall"]
## Animation -> the animation sprite_visual.gd plays next in everyday play (from any frame
## of a looping one, else from its last frame).
const JUNCTIONS := [["fall", "land"], ["land", "idle"], ["land", "run"], ["run", "dash_start"], ["idle", "dash_start"],
		["dash_start", "dash"], ["dash", "dash_end"], ["dash_end", "idle"], ["dash_end", "run"], ["idle", "slash1"],
		["slash1", "slash2"], ["slash2", "slash3"], ["slash1", "idle"], ["slash2", "idle"], ["slash3", "idle"],
		["idle", "crouch"], ["crouch", "idle"], ["crouch", "crouch_slash"], ["crouch_slash", "crouch"],
		["crouch", "crouch_shoot"], ["crouch_shoot", "crouch"], ["dash", "slash_dash"], ["slash_dash", "idle"],
		["warp_in", "idle"], ["idle", "run"], ["run", "idle"], ["jump", "fall"], ["idle", "jump"], ["run", "jump"],
		["hurt", "idle"]]
## IX's planted-foot test: an IK ankle target this close to anims.gd ANKLE_Y.
const PLANTED_EPS := 0.05
## The design sheet's head boxes (refs/sheet6.png, measured without fins; head_box in
## tools/sprites/art/ix_<armor>.json): width, height, centre from the shoulders'
## midpoint (world units).
const SHEET_HEAD := {
	"neutral": [10.94, 9.75, Vector2(0.24, -7.30)],
	"brave": [10.49, 8.91, Vector2(-0.80, -6.26)],
	"boost": [10.03, 10.77, Vector2(0.27, -6.96)],
	"defense": [9.60, 10.22, Vector2(-0.02, -7.71)],
	"ranger": [8.95, 9.90, Vector2(0.10, -6.01)],
	"ultimate": [8.90, 10.10, Vector2(-1.26, -7.89)],
}
## SABLE's and ECHO's whole heads (head.full_rect, world units) as drawn.
const RECORDED_HEAD := {"sable:default": [11.333, 12.333], "echo:default": [14.667, 13.5]}
## Bases of IX's buster stances (each also as "<base>_shoot").
const SHOT_BASES := ["idle", "run_start", "run", "jump", "apex", "fall", "land", "crouch", "dash", "dash_start",
		"dash_end", "air_dash", "wall_slide", "wall_kick", "fly", "glide"]
## Master's (60af2a7) muzzle per armor and base frame: the midpoint of its sheet.json
## shoulder and the buster tip (world units from the feet).
const MASTER_MUZZLE := {
	"neutral": {0: Vector2(9.000, -28.250), 1: Vector2(9.000, -28.100), 2: Vector2(9.000, -27.900), 3: Vector2(9.000, -27.750), 4: Vector2(9.000, -27.900), 5: Vector2(9.000, -28.100), 6: Vector2(10.900, -29.000), 7: Vector2(10.500, -29.050), 8: Vector2(10.450, -28.350), 9: Vector2(10.450, -28.600), 10: Vector2(10.450, -29.050), 11: Vector2(10.450, -29.250), 12: Vector2(10.450, -29.050), 13: Vector2(10.450, -28.600), 14: Vector2(10.450, -28.350), 15: Vector2(10.450, -28.600), 16: Vector2(10.450, -29.050), 17: Vector2(10.450, -29.250), 18: Vector2(10.450, -29.050), 19: Vector2(10.450, -28.600), 20: Vector2(9.750, -27.800), 21: Vector2(9.350, -29.050), 22: Vector2(9.000, -29.000), 23: Vector2(9.000, -29.250), 24: Vector2(9.000, -28.750), 25: Vector2(9.000, -29.000), 26: Vector2(10.900, -27.750), 27: Vector2(9.750, -28.050), 28: Vector2(11.500, -23.800), 29: Vector2(12.400, -19.100), 30: Vector2(13.100, -28.750), 31: Vector2(12.900, -28.950), 32: Vector2(12.400, -30.100), 33: Vector2(8.950, -27.750), 34: Vector2(9.100, -27.650), 35: Vector2(10.100, -29.550), 38: Vector2(9.900, -29.400), 39: Vector2(9.900, -29.000), 40: Vector2(11.750, -29.900), 44: Vector2(10.900, -27.750), 45: Vector2(12.650, -28.650), 46: Vector2(8.350, -26.350), 47: Vector2(9.350, -27.800)},
	"brave": {0: Vector2(11.000, -28.500), 1: Vector2(11.000, -28.350), 2: Vector2(11.000, -28.150), 3: Vector2(11.000, -28.000), 4: Vector2(11.000, -28.150), 5: Vector2(11.000, -28.350), 6: Vector2(13.050, -28.750), 7: Vector2(12.600, -28.900), 8: Vector2(12.550, -28.300), 9: Vector2(12.550, -28.500), 10: Vector2(12.550, -28.950), 11: Vector2(12.550, -29.200), 12: Vector2(12.550, -28.950), 13: Vector2(12.550, -28.500), 14: Vector2(12.550, -28.300), 15: Vector2(12.550, -28.500), 16: Vector2(12.550, -28.950), 17: Vector2(12.550, -29.200), 18: Vector2(12.550, -28.950), 19: Vector2(12.550, -28.500), 20: Vector2(11.800, -27.850), 21: Vector2(11.400, -29.200), 22: Vector2(11.000, -29.250), 23: Vector2(11.000, -29.500), 24: Vector2(11.000, -29.000), 25: Vector2(11.000, -29.250), 26: Vector2(13.050, -27.500), 27: Vector2(11.800, -28.100), 28: Vector2(13.650, -23.350), 29: Vector2(14.500, -18.450), 30: Vector2(15.200, -27.950), 31: Vector2(15.050, -28.150), 32: Vector2(14.500, -29.450), 33: Vector2(10.900, -28.150), 34: Vector2(11.050, -28.000), 35: Vector2(12.200, -29.500), 38: Vector2(11.950, -29.400), 39: Vector2(11.950, -29.000), 40: Vector2(13.900, -29.400), 44: Vector2(13.050, -27.500), 45: Vector2(14.750, -27.950), 46: Vector2(10.250, -26.800), 47: Vector2(11.400, -27.950)},
	"boost": {0: Vector2(9.000, -28.550), 1: Vector2(9.000, -28.400), 2: Vector2(9.000, -28.200), 3: Vector2(9.000, -28.050), 4: Vector2(9.000, -28.200), 5: Vector2(9.000, -28.400), 6: Vector2(11.550, -29.300), 7: Vector2(11.100, -29.400), 8: Vector2(11.000, -28.750), 9: Vector2(11.000, -28.950), 10: Vector2(11.000, -29.400), 11: Vector2(11.000, -29.650), 12: Vector2(11.000, -29.400), 13: Vector2(11.000, -28.950), 14: Vector2(11.000, -28.750), 15: Vector2(11.000, -28.950), 16: Vector2(11.000, -29.400), 17: Vector2(11.000, -29.650), 18: Vector2(11.000, -29.400), 19: Vector2(11.000, -28.950), 20: Vector2(10.200, -28.250), 21: Vector2(9.800, -29.500), 22: Vector2(9.350, -29.500), 23: Vector2(9.350, -29.750), 24: Vector2(9.350, -29.250), 25: Vector2(9.350, -29.500), 26: Vector2(11.550, -28.050), 27: Vector2(10.200, -28.500), 28: Vector2(12.200, -23.950), 29: Vector2(13.200, -19.150), 30: Vector2(13.950, -28.750), 31: Vector2(13.750, -28.900), 32: Vector2(13.200, -30.150), 33: Vector2(9.200, -28.350), 34: Vector2(9.350, -28.200), 35: Vector2(10.650, -29.950), 38: Vector2(10.400, -29.850), 39: Vector2(10.400, -29.450), 40: Vector2(12.500, -30.050), 44: Vector2(11.550, -28.050), 45: Vector2(13.450, -28.700), 46: Vector2(8.550, -26.950), 47: Vector2(9.800, -28.250)},
	"defense": {0: Vector2(8.600, -26.200), 1: Vector2(8.600, -26.050), 2: Vector2(8.600, -25.850), 3: Vector2(8.600, -25.700), 4: Vector2(8.600, -25.850), 5: Vector2(8.600, -26.050), 6: Vector2(11.900, -27.350), 7: Vector2(11.400, -27.450), 8: Vector2(11.250, -26.800), 9: Vector2(11.250, -27.000), 10: Vector2(11.250, -27.450), 11: Vector2(11.250, -27.700), 12: Vector2(11.250, -27.450), 13: Vector2(11.250, -27.000), 14: Vector2(11.250, -26.800), 15: Vector2(11.250, -27.000), 16: Vector2(11.250, -27.450), 17: Vector2(11.250, -27.700), 18: Vector2(11.250, -27.450), 19: Vector2(11.250, -27.000), 20: Vector2(10.400, -26.300), 21: Vector2(9.900, -27.550), 22: Vector2(9.450, -27.550), 23: Vector2(9.450, -27.800), 24: Vector2(9.450, -27.300), 25: Vector2(9.450, -27.550), 26: Vector2(11.900, -26.100), 27: Vector2(10.400, -26.550), 28: Vector2(12.650, -22.050), 29: Vector2(13.700, -17.250), 30: Vector2(14.550, -26.800), 31: Vector2(14.350, -27.000), 32: Vector2(13.700, -28.250), 33: Vector2(9.200, -26.300), 34: Vector2(9.400, -26.200), 35: Vector2(10.900, -28.000), 38: Vector2(10.600, -27.900), 39: Vector2(10.600, -27.500), 40: Vector2(12.950, -28.100), 44: Vector2(11.900, -26.100), 45: Vector2(14.050, -26.750), 46: Vector2(8.550, -24.950), 47: Vector2(9.900, -26.300)},
	"ranger": {0: Vector2(11.900, -24.150), 1: Vector2(11.900, -24.000), 2: Vector2(11.900, -23.800), 3: Vector2(11.900, -23.650), 4: Vector2(11.900, -23.800), 5: Vector2(11.900, -24.000), 6: Vector2(16.200, -25.500), 7: Vector2(15.600, -25.600), 8: Vector2(15.400, -24.950), 9: Vector2(15.400, -25.200), 10: Vector2(15.400, -25.650), 11: Vector2(15.400, -25.850), 12: Vector2(15.400, -25.650), 13: Vector2(15.400, -25.200), 14: Vector2(15.400, -24.950), 15: Vector2(15.400, -25.200), 16: Vector2(15.400, -25.650), 17: Vector2(15.400, -25.850), 18: Vector2(15.400, -25.650), 19: Vector2(15.400, -25.200), 20: Vector2(14.500, -24.500), 21: Vector2(13.900, -25.750), 22: Vector2(13.400, -25.750), 23: Vector2(13.400, -26.000), 24: Vector2(13.400, -25.500), 25: Vector2(13.400, -25.750), 26: Vector2(16.200, -24.250), 27: Vector2(14.500, -24.750), 28: Vector2(17.050, -20.150), 29: Vector2(18.250, -15.250), 30: Vector2(19.200, -24.750), 31: Vector2(18.950, -24.950), 32: Vector2(18.250, -26.250), 33: Vector2(13.050, -24.550), 34: Vector2(13.250, -24.400), 35: Vector2(15.050, -26.200), 38: Vector2(14.700, -26.050), 39: Vector2(14.700, -25.650), 40: Vector2(17.400, -26.200), 44: Vector2(16.200, -24.250), 45: Vector2(18.600, -24.750), 46: Vector2(12.350, -23.150), 47: Vector2(13.900, -24.500)},
	"ultimate": {0: Vector2(8.600, -27.450), 1: Vector2(8.600, -27.300), 2: Vector2(8.600, -27.100), 3: Vector2(8.600, -26.950), 4: Vector2(8.600, -27.100), 5: Vector2(8.600, -27.300), 6: Vector2(11.350, -28.200), 7: Vector2(11.000, -28.350), 8: Vector2(10.950, -27.800), 9: Vector2(10.950, -28.000), 10: Vector2(10.950, -28.450), 11: Vector2(10.950, -28.700), 12: Vector2(10.950, -28.450), 13: Vector2(10.950, -28.000), 14: Vector2(10.950, -27.800), 15: Vector2(10.950, -28.000), 16: Vector2(10.950, -28.450), 17: Vector2(10.950, -28.700), 18: Vector2(10.950, -28.450), 19: Vector2(10.950, -28.000), 20: Vector2(10.300, -27.400), 21: Vector2(9.950, -28.750), 22: Vector2(9.650, -28.850), 23: Vector2(9.650, -29.100), 24: Vector2(9.650, -28.600), 25: Vector2(9.650, -28.850), 26: Vector2(11.350, -26.950), 27: Vector2(10.300, -27.650), 28: Vector2(11.850, -22.800), 29: Vector2(12.600, -17.900), 30: Vector2(13.200, -27.400), 31: Vector2(13.050, -27.600), 32: Vector2(12.600, -28.900), 33: Vector2(9.600, -27.800), 34: Vector2(9.750, -27.600), 35: Vector2(10.650, -29.000), 38: Vector2(10.450, -28.950), 39: Vector2(10.450, -28.550), 40: Vector2(12.100, -28.850), 44: Vector2(11.350, -26.950), 45: Vector2(12.850, -27.400), 46: Vector2(9.000, -26.450), 47: Vector2(9.950, -27.500)},
}
## Checks: per variant one per animation on the floor (26 with the ground slashes, 21
## without: 5 IX armors and ECHO without, IX Brave and SABLE with), one each for joints,
## full_rect and the head's scale; per IX armor one head box, one helmet in the atlas
## and one muzzle; SABLE's and ECHO's head; one rig loaded per character; per variant
## one accessory-step check.
const EXPECTED_CHECKS := (5 * 21 + 21 + 2 * 26) + 8 * 3 + 6 * 3 + 2 + 3 + 8

var _pass := 0
var _fail := 0
var _table: Dictionary


func _initialize() -> void:
	_run_all.call_deferred()


func _run_all() -> void:
	_table = Anims.build()
	for id in CAST:
		var rig := Metrics.rig(id)
		_check(not rig.is_empty() and rig.has("rigs"), "%s rig loads" % id.to_upper())
		if rig.is_empty():
			continue
		for v in CAST[id]:
			var entry: Dictionary = rig.rigs[v]
			var img := Metrics.atlas(id, entry)
			var texels := Metrics.part_texels(entry, img)
			test_floor(id, v, rig, entry, texels)
			test_joints(id, v, entry)
			test_full_rect(id, v, entry, img)
			test_head_scale(id, v, rig, entry)
			test_accessory_steps(id, v, rig, entry)
			if id == "ix":
				test_head_box(v, entry)
				test_helmet_atlas(v, entry, img)
				test_muzzle(v, rig, entry)
			else:
				test_recorded_head(id, v, entry)
		await process_frame
	# A script error aborts a test function silently; make sure every check ran.
	_check(_pass + _fail == EXPECTED_CHECKS, "all %d checks ran (%d)" % [EXPECTED_CHECKS, _pass + _fail])
	print("\n%d passed, %d failed" % [_pass, _fail])
	quit(1 if _fail > 0 else 0)


## Whether frame f stands on a foot (or is a lying / sitting frame).
func _standing(base: String, f: int) -> bool:
	if base == "idle" or Model.REST_ANIMS.has(base):
		return true
	var pose: Dictionary = _table.frames[f]
	if pose.has("idle"):
		return true
	for key in ["na", "fa"]:
		if pose.has(key) and absf((pose[key] as Vector2).y - Anims.ANKLE_Y) < PLANTED_EPS:
			return true
	return false


func test_floor(id: String, v: String, rig: Dictionary, entry: Dictionary, texels: Array) -> void:
	var slashes := SLASHERS.has("%s:%s" % [id, v])
	for anim in Model.GROUND_ANIMS:
		var base := String(anim).trim_suffix("_shoot")
		if SLASH_ANIMS.has(base) and not slashes:
			continue
		var bad := []
		var worst := 0.0
		var frames: Array = rig.anims[anim].frames
		for i in frames.size():
			var f := int(frames[i])
			var low: float = Metrics.lowest(entry, texels, f)[0]
			var ok := low <= FLOOR_TOL and (low >= -FLOOR_TOL or not _standing(base, f))
			if absf(low) > absf(worst):
				worst = low
			if not ok:
				bad.append([i, snappedf(low, 0.01)])
		_check(bad.is_empty(), "%s %s %s on the floor (worst %+.2f, + = below; bad %s)" % [id, v, anim, worst, str(bad)])


## Turn of part i against the torso in frame f (null where either is not drawn).
static func _rel_rot(entry: Dictionary, f: int, i: int, torso: int):
	var p = entry.frames[f][i]
	var t = entry.frames[f][torso]
	if p == null or t == null:
		return null
	return float(p[2]) - float(t[2])


func test_accessory_steps(id: String, v: String, rig: Dictionary, entry: Dictionary) -> void:
	var names := []
	for part in entry.parts:
		names.append(String(part.name))
	var torso := names.find("torso")
	var pairs := []
	for anim in rig.anims:
		if KNOCKDOWN.has(anim):
			continue
		var fr: Array = rig.anims[anim].frames
		for k in range(1, fr.size()):
			pairs.append([int(fr[k - 1]), int(fr[k]), "%s[%d]" % [anim, k]])
	for jn in JUNCTIONS:
		if not (rig.anims.has(jn[0]) and rig.anims.has(jn[1])):
			continue
		var fa: Array = rig.anims[jn[0]].frames
		var to := int(rig.anims[jn[1]].frames[0])
		var from: Array = fa if rig.anims[jn[0]].get("loop", false) else [fa[-1]]
		for f in from:
			pairs.append([int(f), to, "%s->%s" % [jn[0], jn[1]]])
	var worst := 0.0
	var at := "none"
	var bad := []
	var counted := 0
	for i in names.size():
		if not ACC_STEP.has(names[i]):
			continue
		for pr in pairs:
			var a = _rel_rot(entry, pr[0], i, torso)
			var b = _rel_rot(entry, pr[1], i, torso)
			if a == null or b == null:
				continue
			counted += 1
			var d := absf(wrapf(float(b) - float(a), -PI, PI))
			if d / ACC_STEP[names[i]] > worst:
				worst = d / ACC_STEP[names[i]]
				at = "%s %s %.2f" % [names[i], pr[2], d]
			if d > ACC_STEP[names[i]] and bad.size() < 4:
				bad.append("%s %s %.2f" % [names[i], pr[2], d])
	_check(torso >= 0 and bad.is_empty(), "%s %s accessories turn smoothly (%d steps, worst %.0f%% of the limit: %s; bad %s)"
			% [id, v, counted, worst * 100.0, at, str(bad)])


func test_joints(id: String, v: String, entry: Dictionary) -> void:
	var worst := 0.0
	var at := ""
	for f in entry.frames.size():
		var gaps := Metrics.joint_gaps(entry, f)
		for joint in gaps:
			if gaps[joint] > worst:
				worst = gaps[joint]
				at = "%s frame %d" % [joint, f]
	_check(worst < GAP_TOL, "%s %s joints stay closed (widest %.2f at %s)" % [id, v, worst, at])


func test_full_rect(id: String, v: String, entry: Dictionary, img: Image) -> void:
	var head: Dictionary = entry.get("head", {})
	var ok := head.has("rect") and head.has("full_rect") and head.has("full_extras")
	var outside := 0
	var counted := 0
	if ok:
		var full := _rect(head.full_rect)
		for p in entry.parts:
			if String(p.name) != "head":
				continue
			var r := _rect(p.rect)
			ok = ok and r.encloses(full)
			for y in range(r.position.y, r.end.y):
				for x in range(r.position.x, r.end.x):
					if img.get_pixel(x, y).a > 0.0:
						counted += 1
						if not full.has_point(Vector2i(x, y)):
							outside += 1
		for ex in head.full_extras:
			var er := _rect(ex.rect)
			for p in entry.parts:
				if String(p.name) != String(ex.part):
					continue
				var r := _rect(p.rect)
				for y in range(r.position.y, r.end.y):
					for x in range(r.position.x, r.end.x):
						if img.get_pixel(x, y).a > 0.0:
							counted += 1
							if not er.has_point(Vector2i(x, y)):
								outside += 1
	_check(ok and counted > 0 and outside == 0, "%s %s head.full_rect %s holds every head texel (%d of %d outside, extras %s)"
			% [id, v, str(head.get("full_rect")), outside, counted, str(head.get("full_extras", []).map(
			func(e): return e.part))])


func test_head_box(v: String, entry: Dictionary) -> void:
	var m := Heads.measure(v)
	var sheet: Array = SHEET_HEAD[v]
	var dw: float = m.drawn.size.x / float(sheet[0]) - 1.0
	var dh: float = m.drawn.size.y / float(sheet[1]) - 1.0
	var dc: float = (m.drawn_c as Vector2).distance_to(sheet[2])
	# The shipped head part is that head: the whole head rendered as the drawing does has
	# full_rect's size.
	var d := Heads.art(v)
	var hb: Array = d.head_box
	var whole: Image = IxHead.render(v, float(d.density), Vector2i(int(d.canvas[0]), int(d.canvas[1])),
			Rect2(hb[0], hb[1], hb[2], hb[3]), Vector2(d.head_at[0], d.head_at[1]), Color("070a1a")).head
	var used := whole.get_used_rect()
	var full: Array = entry.head.full_rect
	var same := absi(used.size.x - int(full[2])) <= 2 and absi(used.size.y - int(full[3])) <= 2
	_check(absf(dw) <= HEAD_TOL and absf(dh) <= HEAD_TOL and dc <= HEAD_AT and same,
			"IX %s head %.2f x %.2f against the sheet's %.2f x %.2f (%+.1f%%, %+.1f%%), centre %.2f off; shipped head %dx%d, drawn %dx%d"
			% [v, m.drawn.size.x, m.drawn.size.y, sheet[0], sheet[1], dw * 100.0, dh * 100.0, dc, full[2], full[3],
			used.size.x, used.size.y])


## The head part keeps its drawn size (the size the head box measures): in every frame
## its scale is 1 within HEAD_SCALE_TOL.
func test_head_scale(id: String, v: String, rig: Dictionary, entry: Dictionary) -> void:
	var hi := -1
	for i in entry.parts.size():
		if String(entry.parts[i].name) == "head":
			hi = i
	var worst := 0.0
	var at := -1
	var rest := 1.0
	if hi >= 0:
		for f in entry.frames.size():
			var t = entry.frames[f][hi]
			if t == null:
				continue
			var d := absf(float(t[3]) - rest)
			if d > worst:
				worst = d
				at = f
	_check(hi >= 0 and worst <= HEAD_SCALE_TOL and rig.anims.has("idle"), "%s %s head part drawn at scale %.0f in every frame (worst off %.3f at frame %d)"
			% [id, v, rest, worst, at])


## The bare helmet the head box measures (rig.json head.helmet_rect) on the shipped atlas:
## its size against the sheet's head box (HEAD_TOL), inside the head part's rect, and
## its four edges on drawn helmet texels (a box bigger than the drawn helmet would have
## an edge in the clear).
func test_helmet_atlas(v: String, entry: Dictionary, img: Image) -> void:
	var head: Dictionary = entry.get("head", {})
	var ok := head.has("helmet_rect")
	var msg := "missing"
	if ok:
		var hr := _rect(head.helmet_rect)
		var k := float(entry.density)
		var sheet: Array = SHEET_HEAD[v]
		var dw: float = hr.size.x / k / float(sheet[0]) - 1.0
		var dh: float = hr.size.y / k / float(sheet[1]) - 1.0
		var inside := false
		for p in entry.parts:
			if String(p.name) == "head":
				inside = _rect(p.rect).encloses(hr)
		var edges := [0, 0, 0, 0]
		for x in range(hr.position.x, hr.end.x):
			edges[0] += 1 if img.get_pixel(x, hr.position.y).a > 0.5 else 0
			edges[1] += 1 if img.get_pixel(x, hr.end.y - 1).a > 0.5 else 0
		for y in range(hr.position.y, hr.end.y):
			edges[2] += 1 if img.get_pixel(hr.position.x, y).a > 0.5 else 0
			edges[3] += 1 if img.get_pixel(hr.end.x - 1, y).a > 0.5 else 0
		ok = absf(dw) <= HEAD_TOL and absf(dh) <= HEAD_TOL and inside and edges.min() > 0
		msg = "%.2f x %.2f against the sheet's %.2f x %.2f (%+.1f%%, %+.1f%%), in the head part %s, drawn texels on the edges (top, bottom, left, right) %s" \
				% [hr.size.x / k, hr.size.y / k, sheet[0], sheet[1], dw * 100.0, dh * 100.0, str(inside), str(edges)]
	_check(ok, "IX %s helmet in the atlas: %s" % [v, msg])


func test_recorded_head(id: String, v: String, entry: Dictionary) -> void:
	var want: Array = RECORDED_HEAD["%s:%s" % [id, v]]
	var full: Array = entry.head.full_rect
	var k := float(entry.density)
	var w := float(full[2]) / k
	var h := float(full[3]) / k
	_check(absf(w / want[0] - 1.0) <= HEAD_TOL and absf(h / want[1] - 1.0) <= HEAD_TOL,
			"%s head %.2f x %.2f as recorded (%.2f x %.2f)" % [id.to_upper(), w, h, want[0], want[1]])


func test_muzzle(v: String, rig: Dictionary, entry: Dictionary) -> void:
	var worst := 0.0
	var at := ""
	var n := 0
	for base in SHOT_BASES:
		if not rig.anims.has(base):
			continue
		var base_frames: Array = rig.anims[base].frames
		for suffix in ["", "_shoot"]:
			if not rig.anims.has(base + suffix):
				continue
			var frames: Array = rig.anims[base + suffix].frames
			for i in frames.size():
				var master: Vector2 = MASTER_MUZZLE[v][int(base_frames[i])]
				var mz: Array = entry.muzzle[int(frames[i])]
				var dist := Vector2(mz[0], mz[1]).distance_to(master)
				n += 1
				if dist > worst:
					worst = dist
					at = "%s%s[%d]" % [base, suffix, i]
	_check(n > 0 and worst <= SPAWN_TOL, "IX %s muzzle within %.1f of master's spawn line over %d frames (worst %.2f at %s)"
			% [v, SPAWN_TOL, n, worst, at])


static func _rect(a: Array) -> Rect2i:
	return Rect2i(int(a[0]), int(a[1]), int(a[2]), int(a[3]))


func _check(ok: bool, label: String) -> void:
	if ok:
		_pass += 1
		print("  PASS  ", label)
	else:
		_fail += 1
		print("  FAIL  ", label)
