extends SceneTree
## ECLIPSE's part rig (art/characters/eclipse/rig.json, tools/export_rigs.gd) and how
## the boss shows it (scripts/enemies/eclipse.gd):
##   - every animation the fight asks for is in the rig with the old sheet's frames,
##     fps and looping, for both variants (phase 1, limiter release)
##   - anchors: the drawn muzzle of every aiming frame (eclipse.gd re-bends the buster
##     arm per frame, _arm_pose()) is on the line the shots leave from (MUZZLE) without
##     stretching the arm or bending it far from the drawing; the shoulder within
##     SHOULDER_TOL of the old sheet's; the feet on the floor line in the frames on the
##     floor; the helmet / crest top where the old sheet had it
##   - in a fight the body layer shows the buster arm (cannon, no near forearm) while
##     aiming, flips with the facing, swaps to the limit atlas in phase 2, flashes
##     white, draws afterimages and plays the hurt clip when it dies
## Ends with an executed-check guard: a check function that errors out stops counting.
## Run: godot --headless --fixed-fps 60 --path game -s res://tests/eclipse_rig_test.gd

const SpriteVisual = preload("res://scripts/player/sprite_visual.gd")
const Level = preload("res://scripts/level/level.gd")
const Player = preload("res://scripts/player/player.gd")
const InputSetup = preload("res://scripts/core/input_setup.gd")
const Eclipse = preload("res://scripts/enemies/eclipse.gd")

## Animations eclipse.gd _pick_pose() can choose.
const FIGHT_ANIMS := ["idle", "run", "dash", "land", "jump", "apex", "fall", "wall_slide", "wall_kick", "air_dash",
		"hurt"]
## Of those, the ones that can show the buster arm (hurt and wall_kick never do), and the
## standing / clinging ones whose shots leave from eclipse.gd MUZZLE.
const AIM_ANIMS := ["idle", "run", "dash", "land", "jump", "apex", "fall", "wall_slide", "air_dash"]
const GROUND := ["idle", "run", "dash", "land"]
## World units: drawn muzzle to the shot line (the task's 2-unit rule).
const MUZZLE_TOL := 2.0
## World units: the three-quarter drawing carries the near shoulder behind the chest
## like the IX / SABLE / ECHO rigs (the old 1x sheet had it on the chest's front edge).
const SHOULDER_TOL := 5.5
## Radians the per-frame solve may turn the upper arm / the cannon off the drawn arm: a
## flipped elbow or a contorted arm turns 1.5 or more; the dash lean swings the upper
## arm (mostly under the pauldron) back by about 0.66 to keep the cannon level.
const BEND_TOL := 0.8
## World units: soles on the floor line within this (texel rounding, soft edges).
const FLOOR_TOL := 0.6
const EXPECTED := 22

const HIDDEN_MAP := """; @id eclipse_rig_test
#############################
#....#......................#
#....#......................#
#....#......................#
#....#......................#
#....#......................#
#....#......................#
#....#......................#
#....#...........Y..........#
#....d......................#
#....d......................#
#..b.d......................#
#############################
"""

var _pass := 0
var _fail := 0
var _ran := 0


func _initialize() -> void:
	InputSetup.register()
	_run_all.call_deferred()


func _run_all() -> void:
	test_tables()
	test_anchors()
	test_floor_and_head()
	await test_fight_visual()
	_check(_ran == EXPECTED, "all %d checks ran (%d)" % [EXPECTED, _ran])
	print("\n%d passed, %d failed" % [_pass, _fail])
	quit(1 if _fail > 0 else 0)


func test_tables() -> void:
	var rig: Dictionary = SpriteVisual.rig("eclipse")
	_check(not rig.is_empty() and Array(rig.variants) == ["eclipse", "limit"],
			"ECLIPSE has a part rig with the phase 1 and limiter release variants (%s)"
			% str(rig.get("variants", [])))
	var old: Dictionary = SpriteVisual.sheet("eclipse").meta
	var same := true
	var bad := []
	for name in FIGHT_ANIMS:
		var a: Dictionary = rig.anims.get(name, {})
		var o: Dictionary = old.anims[name]
		if a.is_empty() or Array(a.frames) != Array(o.frames) or float(a.fps) != float(o.fps) or bool(a.loop) != bool(o.loop):
			same = false
			bad.append(name)
	_check(same, "every animation the fight plays is in the rig with the sheet's frames, fps and looping %s" % str(bad))
	var full := true
	for v in rig.variants:
		var r: Dictionary = rig.rigs[v]
		var n := int(rig.frame_count)
		full = full and r.frames.size() == n and r.shoulder.size() == n and r.muzzle.size() == n \
				and float(r.density) >= 6.0 and r.arm != null
	_check(full, "both variants hold every frame, a buster arm and art at 6+ texels per unit (%.1f)"
			% float(rig.rigs.eclipse.density))
	var names := []
	for v in rig.variants:
		var list := []
		for d in rig.rigs[v].parts:
			list.append(String(d.name))
		names.append(list)
	_check(names[0] == names[1] and names[0].has("cannon") and names[0].has("head"),
			"the variants share one part list with the head and the cannon (%d parts)" % names[0].size())
	var arm: Dictionary = rig.rigs.eclipse.arm
	var arm_names := []
	for ap in arm.parts:
		arm_names.append(String(ap.name))
	_check(arm_names == ["n_upper", "cannon"] and Array(arm.keep) == ["n_pad"],
			"buster arm: the upper arm and the cannon, the pauldron kept (%s)" % str(arm_names))


func test_anchors() -> void:
	var rig: Dictionary = SpriteVisual.rig("eclipse")
	var old: Dictionary = SpriteVisual.sheet("eclipse").meta
	var tip: Array = old.extras.buster.tip
	var shot := Eclipse.MUZZLE + Vector2(0, -Eclipse.H)
	var b = Eclipse.new()
	var worst := 0.0
	var where := ""
	var worst_old := 0.0
	var reach := true
	var bend := 0.0
	var where_bend := ""
	for v in rig.variants:
		var r: Dictionary = rig.rigs[v]
		var arm: Dictionary = r.arm
		var rest := {}
		for ap in arm.parts:
			rest[String(ap.name)] = float(ap.rot)
		var cannon: Dictionary = arm.parts[arm.parts.size() - 1]
		var u := Vector2(cannon.x, cannon.y).length()
		var c := (Vector2(arm.tip[0], arm.tip[1]) - Vector2(cannon.x, cannon.y)).length()
		for name in AIM_ANIMS:
			for f in rig.anims[name].frames:
				var pose: Dictionary = b._arm_pose(v, int(f))
				var d: float = (pose.tip as Vector2).distance_to(shot)
				if d > worst:
					worst = d
					where = "%s %s %d" % [v, name, f]
				var sh := Vector2(r.shoulder[f][0], r.shoulder[f][1])
				var dist := sh.distance_to(shot)
				reach = reach and dist < u + c and dist > absf(c - u)
				for pn in pose.parts:
					var turn := absf(angle_difference(float(rest[pn]), float(pose.parts[pn][1])))
					if turn > bend:
						bend = turn
						where_bend = "%s %s %d %s" % [v, name, f, pn]
				var o := Vector2(float(old.shoulder[f][0]) + float(tip[0]), float(old.shoulder[f][1]) + float(tip[1]))
				worst_old = maxf(worst_old, o.distance_to(shot))
	b.free()
	_check(worst <= MUZZLE_TOL and worst <= worst_old,
			"drawn muzzle on the shot line in every aiming frame (worst %.3f, %s; the old sheet's tip strayed %.2f)"
			% [worst, where, worst_old])
	_check(reach, "the buster arm reaches the shot line from every aiming frame's shoulder without stretching")
	_check(bend <= BEND_TOL, "the solve turns the arm at most %.2f rad off the drawn arm (worst %.2f, %s)"
			% [BEND_TOL, bend, where_bend])
	var r0: Dictionary = rig.rigs.eclipse
	var f0: int = rig.anims.idle.frames[0]
	var m0 := Vector2(r0.muzzle[f0][0], r0.muzzle[f0][1])
	_check(m0.distance_to(shot) <= 1.0,
			"the drawn arm itself aims at the shot line in idle (%.2f, %.2f vs %.1f, %.1f)" % [m0.x, m0.y, shot.x, shot.y])
	var worst_sh := 0.0
	var where_sh := ""
	for v in rig.variants:
		var r: Dictionary = rig.rigs[v]
		for name in FIGHT_ANIMS:
			for f in rig.anims[name].frames:
				var d := Vector2(r.shoulder[f][0], r.shoulder[f][1]).distance_to(
						Vector2(old.shoulder[f][0], old.shoulder[f][1]))
				if d > worst_sh:
					worst_sh = d
					where_sh = "%s %s %d" % [v, name, f]
	_check(worst_sh <= SHOULDER_TOL, "shoulder within %.1f of the old sheet's in every fight frame (worst %.2f, %s)"
			% [SHOULDER_TOL, worst_sh, where_sh])


## Opaque edge texels of each part (rect texels from the pivot), once per variant.
var _edges := {}


func _part_edges(v: String) -> Array:
	if _edges.has(v):
		return _edges[v]
	var r: Dictionary = SpriteVisual.rig("eclipse").rigs[v]
	var atlas: Image = SpriteVisual.rig_atlas("eclipse", v).get_image()
	atlas.convert(Image.FORMAT_RGBA8)
	var out := []
	for d in r.parts:
		var rect := Rect2i(d.rect[0], d.rect[1], d.rect[2], d.rect[3])
		var pv := Vector2(d.pivot[0], d.pivot[1])
		var pts := PackedVector2Array()
		for y in rect.size.y:
			for x in rect.size.x:
				if atlas.get_pixel(rect.position.x + x, rect.position.y + y).a < 0.5:
					continue
				var edge := false
				for n: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					var q: Vector2i = Vector2i(x, y) + n
					if q.x < 0 or q.y < 0 or q.x >= rect.size.x or q.y >= rect.size.y \
							or atlas.get_pixel(rect.position.x + q.x, rect.position.y + q.y).a < 0.5:
						edge = true
						break
				if edge:
					pts.append(Vector2(x, y) + Vector2(0.5, 0.5) - pv)
		out.append(pts)
	_edges[v] = out
	return out


## [lowest, highest] y (world units, feet origin) of the frame's opaque texels.
func _extent(v: String, f: int, aim := false) -> Array:
	var r: Dictionary = SpriteVisual.rig("eclipse").rigs[v]
	var k := float(r.density)
	var edges := _part_edges(v)
	var lo := -INF
	var hi := INF
	for i in r.parts.size():
		var d: Dictionary = r.parts[i]
		if String(d.layer) == "weapon" and not aim:
			continue
		var e: Array = r.frames[f][i]
		var at := Vector2(e[0], e[1]) * k
		for p in edges[i]:
			var q: Vector2 = at + (p * float(e[3])).rotated(float(e[2]))
			lo = maxf(lo, q.y / k)
			hi = minf(hi, q.y / k)
	return [lo, hi]


func test_floor_and_head() -> void:
	var rig: Dictionary = SpriteVisual.rig("eclipse")
	var worst := 0.0
	var where := ""
	for v in rig.variants:
		for name in GROUND:
			for f in rig.anims[name].frames:
				var lo: float = _extent(v, f)[0]
				if absf(lo) > worst:
					worst = absf(lo)
					where = "%s %s %d (%.2f)" % [v, name, f, lo]
	_check(worst <= FLOOR_TOL, "standing, running, dashing and landing frames touch the floor line (worst %.2f, %s)"
			% [worst, where])
	# Helmet / crest top against the old sheet's (idle frame 0): the same figure size.
	var old_img: Image = (SpriteVisual.sheet("eclipse").tex.full as Texture2D).get_image()
	old_img.convert(Image.FORMAT_RGBA8)
	var meta: Dictionary = SpriteVisual.sheet("eclipse").meta
	var cell := Rect2i(0, 0, int(meta.cell[0]), int(meta.cell[1]))
	var used := old_img.get_region(cell).get_used_rect()
	var old_top := float(used.position.y) - float(meta.origin[1])
	var new_top: float = _extent("eclipse", 0)[1]
	_check(absf(new_top - old_top) <= 3.0, "the figure stands as tall as the old sprite, crest included (top %.1f vs %.1f)"
			% [new_top, old_top])
	# The head with its crest: no smaller than IX's head, no larger than the old
	# sheet's crested helmet.
	var head_full: Array = rig.rigs.eclipse.head.full_rect
	var k := float(rig.rigs.eclipse.density)
	var hw := float(head_full[2]) / k
	var hh := float(head_full[3]) / k
	var ix: Dictionary = SpriteVisual.rig("ix").rigs.neutral
	var ixw := float(ix.head.full_rect[2]) / float(ix.density)
	var ixh := float(ix.head.full_rect[3]) / float(ix.density)
	_check(hw >= ixw and hh >= ixh and hw <= 19.0 and hh <= 19.0,
			"head part (crest included) %.1f x %.1f units (IX's %.1f x %.1f)" % [hw, hh, ixw, ixh])


func test_fight_visual() -> void:
	var lv = Level.new()
	root.add_child(lv)
	lv.load_from_text(HIDDEN_MAP)
	lv.close_door("hidden")
	var arena: Rect2 = lv.arenas.hidden.rect
	var p = Player.new()
	p.scripted = true
	p.env = lv
	p.position = Vector2(arena.position.x + 60.0, arena.end.y - 1.0)
	lv.add_child(p)
	var b = Eclipse.new()
	b.arena = arena
	b.position = lv.arenas.hidden.spawn
	b.player = p
	lv.add_child(b)
	for i in 120:
		await physics_frame
	await process_frame
	var rig: Dictionary = SpriteVisual.rig("eclipse")
	var body = b._body
	_check(body != null and body.parts.size() == rig.rigs.eclipse.parts.size() and b._ghosts.size() == Eclipse.GHOSTS
			and body.pic.texture is ViewportTexture and body.vp.size.x > 0,
			"the boss builds its rig layers (body, %d afterimages), each composed in its own viewport" % Eclipse.GHOSTS)
	# Aiming: cannon shown, near forearm hidden; not aiming: the other way round.
	var names := []
	for d in rig.rigs.eclipse.parts:
		names.append(String(d.name))
	var cannon: Sprite2D = body.parts[names.find("cannon")]
	var fore: Sprite2D = body.parts[names.find("n_fore")]
	b.set_physics_process(false)
	b.state = Eclipse.S.CHARGE
	b.grounded = true
	b.vel = Vector2.ZERO
	b._show_rig(false)
	var aim_ok: bool = b._aim and cannon.visible and not fore.visible
	var tip: Vector2 = b._tip()
	b.state = Eclipse.S.IDLE
	b._muzzle_fx = 0.0
	b._show_rig(false)
	_check(aim_ok and not b._aim and not cannon.visible and fore.visible,
			"the buster arm shows while aiming (cannon over the hidden forearm) and goes away after")
	_check(tip.distance_to(Eclipse.MUZZLE * Vector2(b._vf, 1.0)) <= MUZZLE_TOL,
			"the drawn tip while charging is within %.0f of the shot spawn (%.3f)"
			% [MUZZLE_TOL, tip.distance_to(Eclipse.MUZZLE * Vector2(b._vf, 1.0))])
	# Facing flips the picture; the solid texels go out at the pre-shaded alpha.
	b.facing = -1.0
	b._show_rig(false)
	var mat: ShaderMaterial = body.mat
	_check(body.pic.scale.x < 0.0 and float(mat.get_shader_parameter("solid_alpha")) == Eclipse.SPRITE_ALPHA,
			"facing left flips the body; solid texels at the pre-shaded alpha %.2f" % Eclipse.SPRITE_ALPHA)
	# Hit flash: a white silhouette.
	b._show_rig(true)
	_check(float(mat.get_shader_parameter("amount")) == 1.0 and Color(mat.get_shader_parameter("tint")) == Color.WHITE,
			"hit flash tints the whole body white")
	b._show_rig(false)
	_check(float(mat.get_shader_parameter("amount")) == 0.0, "and lets go after the flash")
	# Phase 2: the limit atlas.
	b.phase2 = true
	b._show_rig(false)
	_check(cannon.texture == SpriteVisual.rig_atlas("eclipse", "limit") and String(body.variant) == "limit",
			"phase 2 swaps every part to the limiter release atlas")
	# Afterimages: one layer per trail entry, tinted and translucent.
	b._trail.clear()
	for i in 3:
		b._trail.append([b.position + Vector2(8.0 * (i + 1), 0.0), 1.0, int(rig.anims.dash.frames[0]), false])
	b._show_rig(false)
	var shown := 0
	for g in b._ghosts:
		if g.pic.visible:
			shown += 1
	var gm: ShaderMaterial = b._ghosts[0].mat
	_check(shown == 3 and float(gm.get_shader_parameter("fade")) < 0.5 and float(gm.get_shader_parameter("amount")) == 1.0
			and b._ghosts[0].vp.render_target_update_mode == SubViewport.UPDATE_ALWAYS
			and b._ghosts[3].vp.render_target_update_mode == SubViewport.UPDATE_DISABLED,
			"afterimages: one tinted, translucent copy per trail entry, idle layers not rendered (%d)" % shown)
	# Death: the hurt clip, blinking.
	b._trail.clear()
	b._death_t0 = b.t
	b._show_rig(false)
	_check(b._anim == "hurt", "the death sequence plays the hurt clip in rig mode")
	lv.queue_free()
	await process_frame
	await physics_frame


func _check(ok: bool, label: String) -> void:
	_ran += 1
	if ok:
		_pass += 1
		print("  PASS  ", label)
	else:
		_fail += 1
		print("  FAIL  ", label)
