extends RefCounted
## Vertical motion tables for the planner, integrated frame by frame exactly like
## player.gd _process_move (jump frame without gravity, kick frame with gravity, jump
## cut to -90 px/s, fall cap, zone multipliers) from the constants in
## tools/level_metrics.json. Everything the planner needs about time is two monotone
## tables per profile:
##   apex_t[A]  latest time (s) the feet can be at height A px above the take-off with
##              no upward speed left (the cut trick: release jump so the apex is A)
##   fall_t[d]  time (s) to fall d px from rest
## so "the feet can be at height h, at the latest, at apex_t[A] + fall_t[A - h]" when
## the arc peaks at A. A horizontal travel of D px is possible iff D <= v * that time.

var m := {}
var dt := 1.0 / 60.0
## key -> {"apex_t": PackedFloat32Array, "max_apex": float, "fall_t": PackedFloat32Array}
var _cache := {}


func _init(metrics: Dictionary) -> void:
	m = metrics
	dt = 1.0 / float(metrics.constants.fps)


func zone_params(zone: String) -> Dictionary:
	var c: Dictionary = m.constants
	match zone:
		"water":
			return {"grav": float(c.water.grav), "cap": float(c.water.cap), "jump": float(c.water.jump)}
		"lowg":
			return {"grav": float(c.lowg.grav), "cap": float(c.lowg.cap), "jump": 1.0}
	return {"grav": 1.0, "cap": float(c.max_fall), "jump": 1.0}


## kind: "jump" (from the floor), "kick" (wall kick, gravity in the kick frame),
## "mini" (ECHO crawler jump x0.85), "drop" (no jump), "lift" (leaving an updraft at
## -160 px/s); zone: "normal", "water", "lowg"; glide: Boost glide (fall cap 40).
func table(kind: String, zone := "normal", glide := false) -> Dictionary:
	var key := "%s/%s/%s" % [kind, zone, glide]
	if _cache.has(key):
		return _cache[key]
	var c: Dictionary = m.constants
	var zp := zone_params(zone)
	var g: float = float(c.gravity) * zp.grav
	var cap: float = zp.cap
	if glide:
		cap = minf(cap, float(c.glide_fall))
	var v0 := 0.0
	var gravity_first := true
	match kind:
		"jump":
			v0 = float(c.jump_velocity) * zp.jump
			gravity_first = false
		"mini":
			v0 = float(c.jump_velocity) * float(c.mini_jump) * zp.jump
			gravity_first = false
		"kick":
			v0 = float(c.jump_velocity)
		"lift":
			v0 = -float(c.lift.target)
		"drop":
			v0 = 0.0
	var cut_v: float = float(c.jump_cut_velocity)
	# Profiles: release jump after `hold` frames (hold = 999: never).
	var profiles := []   # [heights per frame (px above take-off, float)]
	var holds := range(0, 46)
	holds.append(999)
	if v0 <= 0.0:
		holds = [999]
	for hold in holds:
		var vy := -v0
		var y := 0.0
		var hs := PackedFloat32Array([0.0])
		var k := 0
		while k < 120:
			k += 1
			if k > 1 or gravity_first:
				if k > hold + 1 and kind != "lift" and vy < -cut_v:
					vy = -cut_v
				vy = minf(vy + g * dt, cap)
			y += vy * dt
			hs.append(-y)
			if vy >= 0.0:
				break
		profiles.append(hs)
	var max_apex := 0.0
	var apexes := []   # [apex px, apex time s] per profile
	for hs in profiles:
		var top := 0
		for f in hs.size():
			if hs[f] > hs[top]:
				top = f
		apexes.append([hs[top], top * dt])
		max_apex = maxf(max_apex, hs[top])
	var n := int(ceil(max_apex)) + 2
	var apex_t := PackedFloat32Array()
	apex_t.resize(n)
	apex_t.fill(0.0)
	# Latest time to stand still at height A: a profile peaking at A (anywhere in the
	# integer pixel [A, A + 1): heights are whole pixels, so the full jump's 63.25 px apex
	# counts at A = 63 with its own apex time, not one frame early) or under it, or one
	# still rising that bonks a ceiling at A. This table is BASIC_MAX's (the generous
	# side); BASIC_MIN uses apex_hold.
	for A in n:
		var best := 0.0
		for pi in profiles.size():
			var hs: PackedFloat32Array = profiles[pi]
			var apex: float = apexes[pi][0]
			var t_apex: float = apexes[pi][1]
			if apex < A + 1.0:
				best = maxf(best, t_apex)
			else:
				for f in hs.size():
					if hs[f] >= A:
						best = maxf(best, f * dt)
						break
		apex_t[A] = best
	# Falling from rest.
	var fall_t := PackedFloat32Array()
	var vy2 := 0.0
	var y2 := 0.0
	var f2 := 0
	fall_t.append(0.0)
	while fall_t.size() < 4000:
		f2 += 1
		vy2 = minf(vy2 + g * dt, cap)
		y2 += vy2 * dt
		while fall_t.size() <= int(y2) and fall_t.size() < 4000:
			fall_t.append(f2 * dt)
	# Earliest time the feet reach height h (the full-hold profile).
	var up_t := PackedFloat32Array()
	up_t.resize(n)
	var full: PackedFloat32Array = profiles[profiles.size() - 1]
	for h in n:
		var t := 999.0
		for f in full.size():
			if full[f] >= h - 0.001:
				t = f * dt
				break
		up_t[h] = t
	# Holding jump (no release timing): the latest stand-still at height A is a bonk at A
	# (A under the natural apex) or the natural apex itself.
	var apex_hold := PackedFloat32Array()
	apex_hold.resize(n)
	var full_apex_t: float = apexes[profiles.size() - 1][1]
	for A in n:
		apex_hold[A] = up_t[A] if A < max_apex - 0.5 else full_apex_t
	var out := {"apex_t": apex_t, "max_apex": max_apex, "fall_t": fall_t, "v0": v0, "up_t": up_t,
			"apex_hold": apex_hold}
	_cache[key] = out
	return out


## Latest time the feet can be at height `h` (px above take-off, may be negative) on an
## arc whose apex is `A` (A >= h), plus `hold` seconds of altitude hold (hover / flight).
static func t_last(tab: Dictionary, A: int, h: int, hold := 0.0) -> float:
	var at: PackedFloat32Array = tab.apex_t
	var ft: PackedFloat32Array = tab.fall_t
	var a := clampi(A, 0, at.size() - 1)
	var d := clampi(A - h, 0, ft.size() - 1)
	return at[a] + ft[d] + hold


static func t_up(tab: Dictionary, h: int, hold := 0.0) -> float:
	var at: PackedFloat32Array = tab.apex_t
	return at[clampi(h, 0, at.size() - 1)] + hold
