extends RefCounted
## Pose tables for the shared character skeleton (see rig.gd for the keys).
## build() returns {"frames": [pose, ...], "anims": {name: {frames, fps, loop}}}.
## Standing feet are planted with IK ("na" / "fa" = ankle targets).

const ANKLE_Y := -5.0


static func stand(extra := {}) -> Dictionary:
	var p := {"na": Vector2(3.4, ANKLE_Y), "fa": Vector2(-3.6, ANKLE_Y),
			"ns": 0.06, "ne": 0.35, "fs": 0.05, "fe": 0.3}
	p.merge(extra, true)
	return p


static func build() -> Dictionary:
	var frames: Array = []
	var anims := {}
	var add := func(name: String, poses: Array, fps: float, loop: bool) -> void:
		var idx := []
		for p in poses:
			idx.append(frames.size())
			frames.append(p)
		anims[name] = {"frames": idx, "fps": fps, "loop": loop}

	# Idle: slow breathing (pelvis dips, shoulders follow).
	var idle := []
	for k in 6:
		var dip: float = [0.0, 0.3, 0.7, 1.0, 0.7, 0.3][k]
		idle.append(stand({"root": Vector2(0, dip), "ns": 0.06 - dip * 0.05, "fs": 0.05 + dip * 0.05}))
	add.call("idle", idle, 5.0, true)

	# Run start: weight forward, first step (then "run").
	add.call("run_start", [
		stand({"na": Vector2(3.0, ANKLE_Y), "fa": Vector2(-3.0, ANKLE_Y), "lean": 0.25, "root": Vector2(0, 1.0),
				"ns": -0.6, "ne": 0.8, "fs": 0.6, "fe": 0.5}),
		{"na": Vector2(4.0, ANKLE_Y - 3.0), "nf": -0.3, "fa": Vector2(-4.0, ANKLE_Y), "lean": 0.2,
				"root": Vector2(0, 0.5), "ns": -0.8, "ne": 0.9, "fs": 0.7, "fe": 0.6},
	], 16.0, false)
	anims.run_start["next"] = "run"

	# Run: 10-frame cycle. Each foot spends ~40% of the cycle on the ground
	# sliding back, then swings forward lifted (heel kicks up early in the swing).
	var run := []
	for k in 12:
		var ph := float(k) / 12.0
		var p := {"lean": 0.16, "head": -0.06}
		for side in ["n", "f"]:
			var q := fmod(ph + (0.0 if side == "n" else 0.5), 1.0)
			var x: float
			var y := ANKLE_Y
			var foot := 0.0
			if q < 0.4:
				var u := q / 0.4
				x = lerpf(5.5, -5.0, u)
			else:
				var u := (q - 0.4) / 0.6
				x = lerpf(-5.0, 5.5, (1.0 - cos(u * PI)) * 0.5)
				y = ANKLE_Y - sin(u * PI) * 4.5 - (1.0 - u) * 1.2
				foot = -0.7 * (1.0 - u) + 0.2 * u
			p[side + "a"] = Vector2(x, y)
			p[side + "f"] = foot
		# Pelvis: lowest at contact, highest in the flight phase.
		var bob := cos(ph * TAU * 2.0)
		p["root"] = Vector2(0.5, 0.6 + bob * 0.9)
		# Arms swing against the legs.
		var swing := sin(ph * TAU)
		p["ns"] = -0.15 - swing * 0.75
		p["ne"] = 0.9 + swing * 0.2
		p["fs"] = -0.15 + swing * 0.75
		p["fe"] = 0.9 - swing * 0.2
		run.append(p)
	add.call("run", run, 19.0, true)

	# Jump: take-off, rise, apex (tucked), fall (legs reaching down).
	add.call("jump", [
		stand({"na": Vector2(3.0, ANKLE_Y), "fa": Vector2(-2.0, ANKLE_Y), "root": Vector2(0, 2.0), "lean": 0.1,
				"ns": 0.4, "ne": 0.6, "fs": 0.6, "fe": 0.4}),
		{"nh": 0.95, "nk": 1.5, "nf": 0.1, "fh": -0.05, "fk": 0.35, "ff": -0.5, "ns": -0.9, "ne": 0.9,
				"fs": 0.5, "fe": 0.4, "root": Vector2(0, -1), "lean": 0.05},
		{"nh": 0.85, "nk": 1.3, "nf": 0.0, "fh": 0.15, "fk": 0.6, "ff": -0.4, "ns": -0.7, "ne": 1.1,
				"fs": 0.3, "fe": 0.6, "root": Vector2(0, -1.5)},
	], 10.0, false)
	add.call("apex", [
		{"nh": 0.8, "nk": 1.4, "fh": 0.45, "fk": 1.2, "ff": -0.2, "ns": -0.5, "ne": 1.2,
				"fs": 0.2, "fe": 0.9, "root": Vector2(0, -2)},
	], 8.0, false)
	add.call("fall", [
		{"nh": 0.35, "nk": 0.5, "nf": -0.15, "fh": -0.1, "fk": 0.7, "ff": -0.3, "ns": -1.0, "ne": 0.7,
				"fs": 0.7, "fe": 0.3, "root": Vector2(0, -1)},
		{"nh": 0.32, "nk": 0.45, "nf": -0.15, "fh": -0.12, "fk": 0.65, "ff": -0.3, "ns": -1.1, "ne": 0.7,
				"fs": 0.75, "fe": 0.3, "root": Vector2(0, -1.5)},
	], 8.0, true)
	add.call("land", [
		stand({"na": Vector2(3.0, ANKLE_Y), "fa": Vector2(-3.0, ANKLE_Y), "root": Vector2(0, 3.5), "lean": 0.25,
				"ns": -0.5, "ne": 0.8, "fs": 0.5, "fe": 0.6}),
		stand({"na": Vector2(2.5, ANKLE_Y), "fa": Vector2(-2.6, ANKLE_Y), "root": Vector2(0, 1.5), "lean": 0.1,
				"ns": -0.3, "ne": 0.6, "fs": 0.3, "fe": 0.45}),
	], 16.0, false)

	# Crouch (Down on the ground): a deep squat, near foot forward, far heel up, chest
	# leaning over the knees, so shots leave low enough for small enemies.
	add.call("crouch", [
		stand({"na": Vector2(3.8, ANKLE_Y), "fa": Vector2(-3.4, ANKLE_Y), "ff": -0.45, "root": Vector2(0, 12.0),
				"lean": 0.32, "head": -0.2, "ns": -0.5, "ne": 1.0, "fs": 0.3, "fe": 0.9}),
		stand({"na": Vector2(4.2, ANKLE_Y), "fa": Vector2(-3.6, ANKLE_Y), "ff": -0.6, "root": Vector2(0, 22.0),
				"lean": 0.42, "head": -0.3, "ns": -0.6, "ne": 1.1, "fs": 0.35, "fe": 1.0}),
	], 18.0, false)

	# Ground dash: low, leaning, back leg stretched out.
	add.call("dash", [
		{"na": Vector2(6.5, ANKLE_Y), "fa": Vector2(-8.5, ANKLE_Y + 0.5), "ff": -0.5, "lean": 0.5,
				"root": Vector2(0, 3.0), "ns": -1.2, "ne": 0.5, "fs": 1.0, "fe": 0.3, "head": -0.25},
		{"na": Vector2(6.5, ANKLE_Y), "fa": Vector2(-8.5, ANKLE_Y), "ff": -0.45, "lean": 0.48,
				"root": Vector2(0, 2.6), "ns": -1.25, "ne": 0.5, "fs": 1.05, "fe": 0.3, "head": -0.25},
	], 12.0, true)
	add.call("air_dash", [
		{"nh": 0.1, "nk": 0.9, "nf": -0.4, "fh": -0.55, "fk": 0.5, "ff": -0.6, "lean": 0.42,
				"ns": -1.3, "ne": 0.4, "fs": 1.1, "fe": 0.2, "head": -0.25, "root": Vector2(0, 0)},
	], 8.0, false)

	# Wall slide: facing away from the wall (wall behind), back hand on the wall.
	add.call("wall_slide", [
		{"nh": 0.9, "nk": 1.3, "nf": 0.0, "fh": -0.15, "fk": 0.3, "ff": -0.2, "lean": -0.08,
				"ns": 0.3, "ne": 0.7, "fs": -2.4, "fe": -0.5, "root": Vector2(1.0, 0)},
		{"nh": 0.85, "nk": 1.25, "nf": 0.0, "fh": -0.15, "fk": 0.32, "ff": -0.2, "lean": -0.06,
				"ns": 0.32, "ne": 0.72, "fs": -2.4, "fe": -0.5, "root": Vector2(1.0, 0.5)},
	], 6.0, true)
	add.call("wall_kick", [
		{"nh": 1.0, "nk": 1.2, "fh": -0.75, "fk": 0.2, "ff": -0.5, "lean": 0.15, "ns": -0.9, "ne": 0.9,
				"fs": 1.2, "fe": 0.2, "root": Vector2(0, -1)},
	], 10.0, false)

	# Hurt (light hit flinch): one frame of recoil — chest knocked back, head thrown
	# back, arms flung out, front foot off the ground — then a frame of recovery. The
	# player plays it once (sprite_visual.gd); the hidden boss loops it as it breaks up.
	add.call("hurt", [
		{"na": Vector2(5.5, ANKLE_Y - 3.0), "nf": 0.35, "fa": Vector2(-4.0, ANKLE_Y), "lean": -0.5, "head": -0.3,
				"ns": 2.2, "ne": 0.35, "fs": -1.0, "fe": 0.5, "root": Vector2(-4.0, 2.0)},
		{"na": Vector2(4.2, ANKLE_Y), "fa": Vector2(-3.8, ANKLE_Y), "lean": -0.2, "head": 0.1,
				"ns": 1.0, "ne": 0.8, "fs": -0.5, "fe": 0.7, "root": Vector2(-1.5, 3.0)},
	], 12.0, true)

	# Flight (Aero LEG / hover): upright, legs hanging with pointed toes, wings open.
	add.call("fly", [
		{"nh": 0.25, "nk": 0.5, "nf": -0.6, "fh": -0.1, "fk": 0.4, "ff": -0.7, "lean": 0.12, "wing": 1.0,
				"ns": -0.4, "ne": 0.7, "fs": 0.4, "fe": 0.5, "root": Vector2(0, -1)},
		{"nh": 0.22, "nk": 0.45, "nf": -0.65, "fh": -0.12, "fk": 0.38, "ff": -0.75, "lean": 0.12, "wing": 0.85,
				"ns": -0.45, "ne": 0.7, "fs": 0.45, "fe": 0.5, "root": Vector2(0, -0.2)},
	], 10.0, true)
	add.call("glide", [
		{"nh": -0.15, "nk": 0.5, "nf": -0.6, "fh": -0.45, "fk": 0.4, "ff": -0.7, "lean": 0.35, "wing": 1.0,
				"ns": 0.9, "ne": 0.3, "fs": 1.2, "fe": 0.2, "head": -0.2},
	], 8.0, false)

	# Specials: shoulder-first rush, Sky Breaker rise and dive.
	add.call("rush", [
		{"nh": 0.2, "nk": 1.0, "nf": -0.4, "fh": -0.7, "fk": 0.4, "ff": -0.7, "lean": 0.75,
				"ns": -1.5, "ne": 0.2, "fs": 1.3, "fe": 0.2, "head": -0.45, "wing": 0.6},
	], 8.0, false)
	add.call("dive_rise", [
		{"nh": 1.0, "nk": 1.6, "fh": 0.7, "fk": 1.5, "lean": 0.0, "ns": -2.7, "ne": 0.2, "fs": -2.5,
				"fe": 0.3, "root": Vector2(0, -2), "wing": 1.0},
	], 8.0, false)
	add.call("dive", [
		{"nh": 0.05, "nk": 0.15, "nf": -0.9, "fh": -0.05, "fk": 0.2, "ff": -0.9, "lean": 0.1,
				"ns": 0.4, "ne": 0.2, "fs": 0.6, "fe": 0.2, "wing": 0.2},
	], 8.0, false)
	# Dash start (crouch, push off) then "dash"; dash end (brake, recover).
	add.call("dash_start", [
		stand({"na": Vector2(3.0, ANKLE_Y), "fa": Vector2(-2.0, ANKLE_Y), "lean": 0.25, "root": Vector2(0, 3.5),
				"ns": 0.8, "ne": 0.4, "fs": 0.9, "fe": 0.3}),
		{"na": Vector2(6.0, ANKLE_Y), "fa": Vector2(-7.0, ANKLE_Y), "ff": -0.4, "lean": 0.45, "root": Vector2(0, 3.0),
				"ns": -1.0, "ne": 0.5, "fs": 1.0, "fe": 0.3, "head": -0.2},
	], 20.0, false)
	anims.dash_start["next"] = "dash"
	add.call("dash_end", [
		{"na": Vector2(7.0, ANKLE_Y), "fa": Vector2(-3.0, ANKLE_Y), "lean": -0.1, "root": Vector2(0, 2.5),
				"ns": 0.6, "ne": 0.6, "fs": -0.4, "fe": 0.5},
		stand({"root": Vector2(0, 1.5), "lean": 0.05}),
	], 14.0, false)

	# Victory: fist raised (mission complete).
	add.call("victory", [
		stand({"ns": -1.6, "ne": 1.2, "root": Vector2(0, 0.5)}),
		stand({"ns": -2.7, "ne": 0.3, "root": Vector2(0, -0.5), "head": -0.1}),
		stand({"ns": -2.9, "ne": 0.1, "root": Vector2(0, 0.0), "head": -0.12}),
	], 9.0, false)

	# Warp-in: lands from the beam crouched, then stands.
	add.call("warp_in", [
		stand({"na": Vector2(3.0, ANKLE_Y), "fa": Vector2(-3.0, ANKLE_Y), "root": Vector2(0, 4.0), "lean": 0.3,
				"ns": 0.5, "ne": 0.8, "fs": 0.6, "fe": 0.6}),
		stand({"na": Vector2(2.6, ANKLE_Y), "fa": Vector2(-2.6, ANKLE_Y), "root": Vector2(0, 2.0), "lean": 0.15}),
		stand({"root": Vector2(0, 0.6), "lean": 0.04}),
		stand({}),
	], 12.0, false)

	# --- phase 16-2 (heavy hits). New animations are appended here, at the end, so the
	# frame indices above never move (the hidden boss shares this table). ---

	# Knockback (heavy hit, in the air): thrown back first, torso laid back, legs and
	# arms trailing in front; two frames of flailing while it tumbles. Drawn high in the
	# cell with wings folded in, so nothing reaches below the feet in mid-air.
	add.call("knockback", [
		{"nh": 1.25, "nk": 0.5, "nf": 0.3, "fh": 0.85, "fk": 0.9, "ff": 0.1, "lean": -0.95, "head": 0.5,
				"ns": 2.75, "ne": 0.3, "fs": 2.2, "fe": 0.5, "root": Vector2(2.0, 2.0), "wing": -2.0},
		{"nh": 1.0, "nk": 0.75, "nf": 0.2, "fh": 1.3, "fk": 0.45, "ff": 0.3, "lean": -1.1, "head": 0.6,
				"ns": 2.5, "ne": 0.55, "fs": 2.6, "fe": 0.25, "root": Vector2(2.0, 3.0), "wing": -2.0},
	], 10.0, true)

	# Down (heavy hit, landed): flat on the back — the landing frame with the legs and
	# an arm still in the air, then lying still, head raised.
	add.call("down", [
		{"nh": 2.2, "nk": 0.6, "nf": 0.5, "fh": 1.85, "fk": 0.4, "ff": 0.4, "lean": -1.25, "head": 0.7,
				"ns": 2.8, "ne": 0.15, "fs": -0.2, "fe": -0.3, "root": Vector2(-6.0, 25.0)},
		{"nh": 1.9, "nk": 0.75, "nf": 0.6, "fh": 1.6, "fk": 0.25, "ff": 0.5, "lean": -1.4, "head": 0.95,
				"ns": 2.95, "ne": 0.05, "fs": -0.3, "fe": -0.3, "root": Vector2(-6.0, 27.0)},
	], 14.0, false)

	# Get up: sits up on the ground, propped on the near hand planted behind the hip,
	# legs out in front; comes forward into a squat with the feet under the knees (the
	# shins stay near upright: the boots turn with the shins, there is no ankle joint, so
	# a forward shin would dig the toes into the floor); stands.
	add.call("getup", [
		{"nh": 2.15, "nk": 0.8, "fh": 1.95, "fk": 0.5, "lean": -0.45, "head": 0.35,
				"ns": -0.8, "ne": 0.0, "fs": 1.3, "fe": 0.5, "root": Vector2(-5.0, 37.0)},
		stand({"na": Vector2(3.4, ANKLE_Y), "fa": Vector2(2.4, ANKLE_Y), "root": Vector2(-6.0, 12.0),
				"lean": 0.6, "head": -0.3, "ns": 0.2, "ne": 0.7, "fs": 0.6, "fe": 0.6}),
		stand({"na": Vector2(3.6, ANKLE_Y), "fa": Vector2(1.2, ANKLE_Y), "root": Vector2(-3.0, 6.0), "lean": 0.25,
				"head": -0.1, "ns": -0.2, "ne": 0.7, "fs": 0.3, "fe": 0.5}),
	], 14.0, false)

	# Crouch slash (saber attack from a crouch): down on the far knee, torso upright
	# and low, so the sword arm thrusts along the floor.
	add.call("crouch_slash", [
		stand({"na": Vector2(5.8, ANKLE_Y), "fa": Vector2(-6.2, ANKLE_Y), "ff": -0.6, "root": Vector2(3.0, 31.5),
				"lean": 0.0, "head": -0.05, "ns": 1.3, "ne": 0.2, "fs": -0.7, "fe": 0.6}),
	], 10.0, false)

	# Down without room to lie flat (heavy hit, a wall or the edge of the floor behind):
	# slumped sitting on the ground, back upright, head hanging, legs out in front.
	add.call("down_wall", [
		{"nh": 2.15, "nk": 0.8, "fh": 1.95, "fk": 0.5, "lean": -0.12, "head": 0.45,
				"ns": 1.0, "ne": 0.7, "fs": 0.8, "fe": 0.7, "root": Vector2(2.0, 37.0)},
	], 10.0, false)

	# Cape / coat swing per animation (radians backwards; falling lifts it up).
	var flow := {"run_start": [0.3, 0.45], "jump": [0.1, 0.35, 0.45], "apex": [0.7], "fall": [1.7, 1.9],
			"land": [0.5, 0.2], "dash": [1.15, 1.2], "air_dash": [1.25], "wall_slide": [1.5, 1.6], "wall_kick": [0.8],
			"hurt": [-0.25, -0.15], "fly": [0.45, 0.55], "glide": [1.0], "rush": [1.35], "dive_rise": [-0.1],
			"dive": [2.3], "crouch": [0.25, 0.35], "dash_start": [0.2, 0.8], "dash_end": [0.6, 0.25], "victory": [0.1, 0.15, 0.12],
			"knockback": [-0.8, -0.6], "down": [-1.1, -1.1], "getup": [1.5, 0.9, 0.3], "crouch_slash": [1.2], "down_wall": [-1.7]}
	for name in flow:
		var fr: Array = anims[name].frames
		for i in fr.size():
			frames[fr[i]]["flow"] = flow[name][mini(i, flow[name].size() - 1)]
	var rf: Array = anims.run.frames
	for i in rf.size():
		frames[rf[i]]["flow"] = 0.5 + 0.08 * sin(float(i) / rf.size() * TAU * 2.0)

	# --- phase 17 (whole-body attack motions). Appended here, at the end, so every frame
	# index above stays where it was (the hidden boss shares this table). ---

	# Shooting stances (IX's buster, ECHO's pistols): "<base>_shoot" for every animation
	# a shot can leave in, with the base's frame count, fps and loop, so the game swaps
	# between the two without losing the step. Legs, pelvis and cape flow are the base
	# frame's; the upper body leans into the shot, the head looks level at the target,
	# the far arm comes forward to brace. The weapon arm, the far hand's grip on it, the
	# recoil kick and the charge tremor are posed on top at run time (sprite_visual.gd).
	for base in SHOOT_BASES:
		var src: Dictionary = anims[base]
		var poses := []
		for fi in src.frames:
			poses.append(shoot_pose(frames[fi], base, fi in anims.idle.frames))
		add.call(base + "_shoot", poses, src.fps, src.loop)
		if src.has("next"):
			anims[base + "_shoot"]["next"] = String(src.next) + "_shoot"

	# Saber slashes (SABLE, IX's Brave blade). These play by swing progress, not by time:
	# frame i of n covers progress [i / n, (i + 1) / n) of the swing (sprite_visual.gd),
	# so a fast style and a slow one show the same motion. Each is the whole body:
	# anticipation (weight back, the far arm reaching out), a torso twist and a step
	# into the strike, the far arm thrown back against the blade, follow-through and
	# recovery. The sword arm keeps turning about the shoulder at run time on top.
	var A := ANKLE_Y
	# Combo 1: overhead chop from behind the head down to the ground in front.
	add.call("slash1", keyed([
		[0.0, _sw({"na": Vector2(3.6, A), "fa": Vector2(-3.2, A), "root": Vector2(-1.5, 2.0), "lean": -0.12,
				"head": 0.02, "fs": 1.5, "fe": 0.5, "flow": 0.25})],
		[0.3, _sw({"na": Vector2(5.0, A), "fa": Vector2(-3.4, A), "root": Vector2(2.0, 4.0), "lean": 0.3,
				"head": -0.2, "fs": 0.2, "fe": 0.6, "flow": 0.6})],
		[0.55, _sw({"na": Vector2(5.4, A), "fa": Vector2(-3.6, A), "root": Vector2(3.5, 6.5), "lean": 0.55,
				"head": -0.35, "fs": -1.1, "fe": 0.4, "flow": 1.0})],
		[0.8, _sw({"na": Vector2(5.4, A), "fa": Vector2(-3.6, A), "root": Vector2(3.5, 6.0), "lean": 0.5,
				"head": -0.3, "fs": -1.3, "fe": 0.5, "flow": 0.8})],
		[1.0, _sw({"na": Vector2(4.8, A), "fa": Vector2(-3.4, A), "root": Vector2(2.0, 3.5), "lean": 0.25,
				"head": -0.12, "fs": -0.5, "fe": 0.6, "flow": 0.4})],
	], 6), SLASH_FPS, false)
	# Combo 2: a rising cut from low in front up over the head, the body uncoiling upwards.
	add.call("slash2", keyed([
		[0.0, _sw({"na": Vector2(5.0, A), "fa": Vector2(-3.2, A), "root": Vector2(1.5, 7.0), "lean": 0.45,
				"head": -0.3, "fs": -0.6, "fe": 0.6, "flow": 0.5})],
		[0.3, _sw({"na": Vector2(5.2, A), "fa": Vector2(-3.4, A), "root": Vector2(2.5, 3.5), "lean": 0.15,
				"head": -0.25, "fs": -0.9, "fe": 0.3, "flow": 0.6})],
		[0.55, _sw({"na": Vector2(5.2, A), "fa": Vector2(-3.6, A), "root": Vector2(2.5, 1.5), "lean": -0.18,
				"head": -0.2, "fs": -1.5, "fe": 0.2, "flow": 0.9})],
		[0.8, _sw({"na": Vector2(5.0, A), "fa": Vector2(-3.6, A), "root": Vector2(2.0, 1.5), "lean": -0.12,
				"head": -0.12, "fs": -1.3, "fe": 0.4, "flow": 0.7})],
		[1.0, _sw({"na": Vector2(4.6, A), "fa": Vector2(-3.4, A), "root": Vector2(1.5, 2.5), "lean": 0.05,
				"head": -0.05, "fs": -0.6, "fe": 0.5, "flow": 0.4})],
	], 6), SLASH_FPS, false)
	# Combo 3 (the big one, also the parry counter): a deep coil with the far arm pointing
	# at the target, then a long lunge that drives the blade into the ground.
	add.call("slash3", keyed([
		[0.0, _sw({"na": Vector2(3.4, A), "fa": Vector2(-3.0, A), "root": Vector2(-2.5, 3.0), "lean": -0.3,
				"head": 0.05, "fs": 1.8, "fe": 0.25, "flow": 0.1})],
		[0.18, _sw({"na": Vector2(3.6, A), "fa": Vector2(-3.2, A), "root": Vector2(-2.0, 4.5), "lean": -0.26,
				"head": 0.02, "fs": 1.7, "fe": 0.3, "flow": 0.15})],
		[0.4, _sw({"na": Vector2(5.6, A), "fa": Vector2(-4.0, A), "root": Vector2(4.0, 7.0), "lean": 0.45,
				"head": -0.3, "fs": 0.0, "fe": 0.5, "flow": 1.0})],
		[0.6, _sw({"na": Vector2(6.0, A), "fa": Vector2(-4.4, A), "root": Vector2(6.0, 11.0), "lean": 0.75,
				"head": -0.45, "fs": -1.5, "fe": 0.3, "flow": 1.3})],
		[0.85, _sw({"na": Vector2(6.0, A), "fa": Vector2(-4.4, A), "root": Vector2(6.0, 10.5), "lean": 0.7,
				"head": -0.4, "fs": -1.7, "fe": 0.35, "flow": 1.0})],
		[1.0, _sw({"na": Vector2(5.8, A), "fa": Vector2(-4.2, A), "root": Vector2(4.5, 7.5), "lean": 0.45,
				"head": -0.25, "fs": -0.9, "fe": 0.5, "flow": 0.6})],
	], 8), SLASH_FPS, false)
	# Air slash: tucked, the whole body turning one somersault with the blade.
	var air := []
	for i in 8:
		var k := (i + 0.5) / 8.0
		air.append(_sw({"nh": 0.9, "nk": 1.7, "nf": -0.3, "fh": 0.45, "fk": 1.5, "ff": -0.4, "lean": 0.25,
				"head": -0.1, "fs": 0.7, "fe": 1.3, "root": Vector2(0, -3), "flow": 1.2,
				"spin": TAU * (k - 0.06 * sin(k * TAU))}))
	add.call("slash_air", air, SLASH_FPS, false)
	# Dash slash: drawn back, then a long lunge with the sword arm thrust out ahead.
	add.call("slash_dash", keyed([
		[0.0, _sw({"na": Vector2(5.0, A), "fa": Vector2(-6.0, A), "ff": -0.4, "root": Vector2(-1.0, 3.0), "lean": 0.3,
				"head": -0.25, "fs": 1.0, "fe": 0.3, "flow": 1.0})],
		[0.25, _sw({"na": Vector2(6.2, A), "fa": Vector2(-7.6, A), "ff": -0.5, "root": Vector2(3.0, 4.5), "lean": 0.66,
				"head": -0.5, "fs": -1.6, "fe": 0.2, "flow": 1.3})],
		[0.6, _sw({"na": Vector2(6.2, A), "fa": Vector2(-7.6, A), "ff": -0.5, "root": Vector2(3.5, 4.5), "lean": 0.68,
				"head": -0.5, "fs": -1.7, "fe": 0.2, "flow": 1.3})],
		[1.0, _sw({"na": Vector2(5.6, A), "fa": Vector2(-6.6, A), "ff": -0.45, "root": Vector2(1.5, 3.5), "lean": 0.45,
				"head": -0.3, "fs": -0.8, "fe": 0.4, "flow": 1.1})],
	], 5), SLASH_FPS, false)
	# Wall slash: still sliding (legs and the hand on the wall as in wall_slide), the
	# chest twisting out from the wall into the cut.
	var wall_legs := {"nh": 0.9, "nk": 1.3, "nf": 0.0, "fh": -0.15, "fk": 0.3, "ff": -0.2, "fs": -2.4, "fe": -0.5,
			"root": Vector2(1.0, 0.0), "flow": 1.5}
	var wall_keys := []
	for key in [[0.0, -0.18, 0.08], [0.35, 0.22, -0.2], [0.65, 0.32, -0.28], [1.0, 0.1, -0.08]]:
		var p := _sw(wall_legs.duplicate())
		p["lean"] = key[1]
		p["head"] = key[2]
		wall_keys.append([key[0], p])
	add.call("slash_wall", keyed(wall_keys, 5), SLASH_FPS, false)
	# Crouch slash: down on the far knee, the chest turned back with the blade behind,
	# then twisting forward as the blade sweeps round low along the floor.
	add.call("crouch_slash", keyed([
		[0.0, _sw({"na": Vector2(5.4, A), "fa": Vector2(-6.0, A), "ff": -0.6, "root": Vector2(1.0, 30.0), "lean": -0.14,
				"head": 0.06, "fs": 1.3, "fe": 0.4, "flow": 0.8})],
		[0.35, _sw({"na": Vector2(5.8, A), "fa": Vector2(-6.2, A), "ff": -0.6, "root": Vector2(3.0, 31.5), "lean": 0.18,
				"head": -0.15, "fs": -0.3, "fe": 0.6, "flow": 1.1})],
		[0.6, _sw({"na": Vector2(5.8, A), "fa": Vector2(-6.2, A), "ff": -0.6, "root": Vector2(4.0, 32.0), "lean": 0.34,
				"head": -0.22, "fs": -1.1, "fe": 0.4, "flow": 1.3})],
		[1.0, _sw({"na": Vector2(5.8, A), "fa": Vector2(-6.2, A), "ff": -0.6, "root": Vector2(3.0, 31.5), "lean": 0.12,
				"head": -0.08, "fs": -0.6, "fe": 0.5, "flow": 1.0})],
	], 6), SLASH_FPS, false)
	return {"frames": frames, "anims": anims}


## Nominal rate of the slash animations for anything that plays them by time (the
## game plays them by swing progress).
const SLASH_FPS := 24.0
## Animations a shot can leave in (each gets a "<base>_shoot" stance, see build()).
const SHOOT_BASES := ["idle", "run_start", "run", "jump", "apex", "fall", "land", "crouch", "dash", "dash_start",
		"dash_end", "air_dash", "wall_slide", "wall_kick", "fly", "glide"]
## Torso lean the stance pulls towards while shooting (radians, + forward): a little
## into the shot standing and running. Only ever forward of the base frame's own lean
## (shoot_pose()): a stance never straightens a leaning body, so the near shoulder, and
## with it every shot anchor, never moves back from where the base frame has it (a
## shot from a crouch or a dash still hits what it hit before).
const SHOOT_LEAN := {"idle": 0.14, "run_start": 0.2, "run": 0.22, "jump": 0.1, "apex": 0.08, "fall": 0.08,
		"land": 0.16, "crouch": 0.3, "dash": 0.36, "dash_start": 0.3, "dash_end": 0.0, "air_dash": 0.32,
		"wall_slide": 0.08, "wall_kick": 0.12, "fly": 0.12, "glide": 0.26}
## How far the stance pulls the base frame's lean towards SHOOT_LEAN (the rest keeps
## the base animation's own torso motion).
const SHOOT_PULL := 0.7


## The shooting stance on top of base frame `p` (see build()). `idle`: the base is an
## idle frame, which each drawing replaces with its own standing pose (the lean is
## then added to the drawing's own, cutout_model.gd variant_joints()).
static func shoot_pose(p: Dictionary, base: String, idle: bool) -> Dictionary:
	var q := p.duplicate()
	var lean: float = p.get("lean", 0.0)
	var target: float = SHOOT_LEAN.get(base, lean)
	var stance: float = maxf(lean, lean + (target - lean) * SHOOT_PULL)
	q["dlean"] = stance - lean
	# Eyes level on the target, whatever the torso does (a drawing's own head tilt kept).
	q["head_aim"] = 0.0
	# Near arm forward (the weapon arm replaces it), far arm forward and down, its hand
	# under the weapon (sprite_visual.gd puts it on the weapon itself).
	q["ns"] = 1.25 - stance
	q["ne"] = 0.2
	q["fs"] = 0.95 - stance
	q["fe"] = 0.75
	q["shoot"] = true
	if idle:
		q["idle"] = true
	return q


## A slash pose: the near arm held out forward (the sword arm replaces it in the game).
static func _sw(p: Dictionary) -> Dictionary:
	var q := {"ns": 1.3, "ne": 0.25}
	q.merge(p, true)
	return q


## `n` poses for a progress-driven animation: pose i sits at progress (i + 0.5) / n,
## blended (smoothly) between the keyframes round it. keys = [[progress, pose], ...]
## in order, every pose with the same keys (floats and Vector2s blend).
static func keyed(keys: Array, n: int) -> Array:
	var out := []
	for i in n:
		var k := (i + 0.5) / n
		var a: Array = keys[0]
		var b: Array = keys[-1]
		for ki in keys.size() - 1:
			if k >= float(keys[ki][0]) and k <= float(keys[ki + 1][0]):
				a = keys[ki]
				b = keys[ki + 1]
				break
		var span: float = float(b[0]) - float(a[0])
		var t := 0.0 if span <= 0.0 else clampf((k - float(a[0])) / span, 0.0, 1.0)
		t = t * t * (3.0 - 2.0 * t)
		var p := {}
		for key in a[1]:
			var va = a[1][key]
			var vb = b[1].get(key, va)
			p[key] = lerp(va, vb, t) if typeof(va) in [TYPE_FLOAT, TYPE_INT, TYPE_VECTOR2] else va
		out.append(p)
	return out
