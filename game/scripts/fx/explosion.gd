extends Node2D
## Short-lived burst used for hits, enemy deaths and the player's death.
## Drawn with the HD kit (scripts/hd/hd_draw.gd) to the energy rule (HD_WORLD.md §2.6:
## fire is energy, no ink). Size tiers (§2.6 table): size <= 7 is a hit spark; 8..22 a
## blast (enemy death 12); `big` (30) the boss / player death. A blast is, in time:
## an opening white flash, fire puffs whose radial ramp runs white -> yellow -> orange ->
## red and cools over the life, a double shock ring (wide faint + thin bright), debris
## streaks of different lengths, embers, and desaturated smoke after 30 % of the life.
## Three layers: the normal-blend body (fire puffs, smoke: opaque, they cover), the
## ADDITIVE front layer (flash, heart bleed, rings, debris, embers: everything under
## 0.6 alpha, rule E1) and the additive halo behind. Every frame of each is a cached
## mesh (FRAMES over the life, 3 variants), built at REF size and scaled.
## z_index 20 lifts it out of the enemy CanvasGroup's buffer, so pixel_shade never
## touches it (even when an enemy spawns it there).

const Autoloads = preload("res://scripts/core/autoloads.gd")
const HdDraw = preload("res://scripts/hd/hd_draw.gd")
const HdStyle = preload("res://scripts/hd/hd_style.gd")

var big := false
var size := 12.0
var duration := 0.35
## Optional colour for hit sparks and debris (the shot's colour); alpha 0 = amber.
var tint := Color(0, 0, 0, 0)
var _t := 0.0
var _seed := 0
var _halo: Node2D
var _add: Node2D


func _ready() -> void:
	z_index = 20
	if big:
		size = 30.0
		duration = 0.9
		Autoloads.sfx("big_explosion")
	_seed = hash(Vector2i(position.round()))
	_halo = HdDraw.glow_layer(self, _draw_halo, true)
	_add = HdDraw.glow_layer(self, _draw_add, false)


func _process(delta: float) -> void:
	_t += delta
	if _t >= duration:
		queue_free()
	else:
		queue_redraw()


const FRAMES := 24
## Blasts are built at this size and scaled (feathers stay about one device pixel
## from size 9 to 30).
const REF := 16.0


func _is_spark() -> bool:
	return size <= 7.0 and not big


func _frame() -> int:
	return int(clampf(_t / duration, 0.0, 0.999) * FRAMES)


func _draw() -> void:
	_halo.queue_redraw()
	_add.queue_redraw()
	var f := _frame()
	var v := _seed % 3
	var tones := _accent()
	var tk: int = (tones[2] as Color).to_rgba32()
	if _is_spark():
		HdDraw.cached(self, ["xspark", tk, v, int(size * 4.0), f], paint_spark.bind(tones, v, size, f))
	else:
		var sc := size / REF
		HdDraw.cached(self, ["xblast", v, big, f], paint_blast.bind(v, big, f),
				Transform2D(0.0, Vector2(sc, sc), 0.0, Vector2.ZERO))


func _draw_add(ci: CanvasItem) -> void:
	var f := _frame()
	var v := _seed % 3
	var tones := _accent()
	var tk: int = (tones[2] as Color).to_rgba32()
	if _is_spark():
		HdDraw.cached(ci, ["xspark_add", tk, v, int(size * 4.0), f], paint_spark_add.bind(tones, v, size, f))
	else:
		var sc := size / REF
		HdDraw.cached(ci, ["xblast_add", tk, v, big, f], paint_blast_add.bind(tones, v, big, f),
				Transform2D(0.0, Vector2(sc, sc), 0.0, Vector2.ZERO))


## Every [key, painter] pair of the common bursts (amber spark of the tap shot, cyan of
## the mid shot, the enemy-death blast), for HdDraw.prewarm at stage build.
static func prewarm_entries() -> Array:
	var out := []
	for v in 3:
		for f in FRAMES:
			out.append([["xblast", v, false, f], paint_blast.bind(v, false, f)])
			var tones := [FIRE_T[0], FIRE_T[1], FIRE_T[2], FIRE_T[3]]
			var tk: int = (tones[2] as Color).to_rgba32()
			out.append([["xblast_add", tk, v, false, f], paint_blast_add.bind(tones, v, false, f)])
			for t in [tones, _tint_tones(HdStyle.CYAN[1])]:
				var k2: int = (t[2] as Color).to_rgba32()
				out.append([["xspark", k2, v, 20, f], paint_spark.bind(t, v, 5.0, f)])
				out.append([["xspark_add", k2, v, 20, f], paint_spark_add.bind(t, v, 5.0, f)])
	return out


static func _rnd(v: int, n: int) -> float:
	return float(posmod(hash(v * 977 + n * 7919), 1000)) / 1000.0


## Spark / debris tones [white, light, mid, deep] of the default amber fire.
const FIRE_T := [Color("fffbea"), Color("ffe08a"), Color("ffb43c"), Color("f06a28")]


static func _tint_tones(c: Color) -> Array:
	return [Color.WHITE, c.lightened(0.45), c, c.darkened(0.4)]


func _accent() -> Array:
	if tint.a > 0.0:
		return _tint_tones(tint)
	return FIRE_T


## Hit spark, opaque part: the hex flash body with its white heart (first 35 %).
static func paint_spark(tones: Array, v: int, s: float, f: int) -> void:
	var k := (f + 0.5) / FRAMES
	if k < 0.35:
		var fl := 1.0 - k / 0.35
		HdDraw.energy(null, HdDraw.ngon(Vector2.ZERO, s * 0.45 * (0.6 + fl), 6, v * 0.5),
				[tones[3], tones[2], tones[1], tones[0]], s * 0.45, Vector2.ZERO)


## Hit spark, additive part: flash bloom, four-point glint, a soft shock front (thick
## inside, fading out: never a thin reticle) and six rays thrown from the centre.
static func paint_spark_add(tones: Array, v: int, s: float, f: int) -> void:
	var k := (f + 0.5) / FRAMES
	if k < 0.3:
		var fl := 1.0 - k / 0.3
		HdDraw.radial(null, Vector2.ZERO, s * (0.9 + 0.5 * fl), [[0.0, Color(tones[0], fl)], [0.35, Color(tones[1], 0.7 * fl)],
				[1.0, Color(tones[2], 0.0)]])
		HdDraw.star(null, Vector2.ZERO, s * (1.1 + 0.6 * (1.0 - fl)), 0.6, Color(tones[0], fl), PI * 0.25 + v * 0.3)
	var kr := clampf((k - 0.08) / 0.6, 0.0, 1.0)
	if kr > 0.0 and kr < 1.0:
		HdDraw.ring_grad(null, Vector2.ZERO, s * (0.6 + 1.0 * kr), s * 0.45 * (1.0 - kr * 0.5), Color(tones[1], 0.8 * (1.0 - kr)))
	var ease := 1.0 - (1.0 - k) * (1.0 - k)
	for i in 6:
		var d := Vector2.from_angle(i * TAU / 6.0 + _rnd(v, i) * 0.6)
		var r := s * (0.5 + (0.9 + 0.6 * _rnd(v, i + 30)) * ease)
		var length := s * (0.8 - 0.5 * k)
		HdDraw.streak(null, d * maxf(r - length, s * 0.15), d * r, 0.9 * (1.0 - k) + 0.25,
				Color(tones[1 if i % 2 == 0 else 2], 1.0 - k * k), Color(tones[0], 1.0 - k))


## Blast, opaque part at REF size, frame f: smoke behind (desaturated ramp, lit tops,
## soft edges), then the fire puffs: radial ramps from the heart colour out to a cooler
## rim, cooling through HdStyle.FIRE as the blast ages.
static func paint_blast(v: int, big: bool, f: int) -> void:
	var k := (f + 0.5) / FRAMES
	var s := REF
	if k > 0.3:
		var sk := (k - 0.3) / 0.7
		for i in (5 if big else 3):
			var p := Vector2((_rnd(v, i + 120) - 0.5) * s * 1.2, -s * (0.2 + 0.75 * sk) - i * 2.0)
			var r := s * (0.28 + 0.28 * sk) * (0.8 + 0.4 * _rnd(v, i + 140))
			var a := 0.85 * minf(sk * 4.0, 1.0) * (1.0 - sk * sk)
			HdDraw.radial(null, p, r, [[0.0, Color(HdStyle.SMOKE, a)], [0.6, Color(HdStyle.SMOKE.darkened(0.25), a)],
					[1.0, Color(HdStyle.SMOKE.darkened(0.4), 0.0)]])
			HdDraw.radial(null, p + Vector2(-0.22, -0.3) * r, r * 0.5, [[0.0, Color(HdStyle.SMOKE.lightened(0.28), a * 0.9)],
					[1.0, Color(HdStyle.SMOKE.lightened(0.1), 0.0)]])
	for i in _puffs(big):
		var pf := _puff(v, big, i, k)
		if pf.is_empty():
			continue
		var heat: float = pf.heat
		var r: float = pf.r
		HdDraw.radial(null, pf.pos, r, [[0.0, _fire(heat)], [0.45, _fire(heat + 0.8)], [0.8, _fire(heat + 1.5)],
				[1.0, _fire(heat + 1.9)]])


## Blast, additive part at REF size: the opening flash (frames 0..2), the white heart
## bleeding out of each young puff, the double shock ring, debris streaks and embers.
static func paint_blast_add(tones: Array, v: int, big: bool, f: int) -> void:
	var k := (f + 0.5) / FRAMES
	var s := REF
	var fire: Array = HdStyle.FIRE
	if k < 0.13:
		var fl := 1.0 - k / 0.13
		HdDraw.radial(null, Vector2.ZERO, s * 1.25, [[0.0, Color(fire[0], fl)], [0.4, Color(fire[1], 0.85 * fl)],
				[1.0, Color(fire[2], 0.0)]])
		HdDraw.star(null, Vector2.ZERO, s * 1.5, s * 0.08, Color(fire[0], fl), PI * 0.25 + v * 0.2)
	for i in _puffs(big):
		var pf := _puff(v, big, i, k)
		if pf.is_empty():
			continue
		var heat: float = pf.heat
		var r: float = pf.r
		HdDraw.radial(null, pf.pos, r * 1.55, [[0.0, Color(_fire(heat), 0.0)], [0.55, Color(_fire(heat + 0.6), 0.45)],
				[1.0, Color(_fire(heat + 1.2), 0.0)]])
		if heat < 2.2:
			var hot := 1.0 - heat / 2.2
			HdDraw.radial(null, pf.pos + Vector2(-0.2, -0.22) * r, r * 0.6, [[0.0, Color(fire[0], 0.9 * hot)],
					[1.0, Color(fire[1], 0.0)]])
	# Double shock ring: wide faint, then a thin bright front just inside it.
	var ease := 1.0 - pow(1.0 - k, 2.0)
	if k < 0.5:
		var kr := k / 0.5
		HdDraw.ring_grad(null, Vector2.ZERO, s * (0.5 + 1.35 * ease), s * (0.55 * (1.0 - kr) + 0.15),
				Color(fire[2], 0.4 * (1.0 - kr)), 0.6)
	if k < 0.36:
		var kr := k / 0.36
		HdDraw.ring_grad(null, Vector2.ZERO, s * (0.45 + 1.15 * ease), 1.4, Color(fire[0], 0.95 * (1.0 - kr)))
	# Debris: hot-headed streaks of different lengths, 1.5 wide, sagging under gravity.
	if k < 0.75:
		var m := 10 if big else 8
		for j in m:
			var dir := Vector2.from_angle(_rnd(v, j + 200) * TAU)
			var speed := 0.8 + 0.9 * _rnd(v, j + 240)
			var p := dir * s * (0.35 + speed * 1.2 * ease) + Vector2(0, s * 0.6 * k * k)
			var length := s * (0.15 + 0.35 * _rnd(v, j + 260)) * (1.0 - k * 0.6)
			var a := 1.0 - smoothstep(0.5, 0.75, k)
			HdDraw.streak(null, p - dir * length, p, 1.5 * (0.7 + 0.6 * _rnd(v, j + 280)),
					Color(tones[2], a), Color(tones[0], a))
	# Embers: small bright motes drifting down and cooling, flickering.
	if k > 0.3:
		var ek := (k - 0.3) / 0.7
		for j in (10 if big else 7):
			if (j + f) % 4 == 0:
				continue
			var dir := Vector2.from_angle(_rnd(v, j + 300) * TAU)
			var p := dir * s * (0.5 + 0.6 * _rnd(v, j + 320)) * (0.7 + 0.5 * ek) + Vector2(0, s * 0.35 * ek * ek)
			var col: Color = fire[1].lerp(fire[3], ek)
			HdDraw.poly(null, HdDraw.ngon(p, 0.35 + 0.35 * _rnd(v, j + 340), 4, PI * 0.25), Color(col, 1.0 - ek))


static func _puffs(big: bool) -> int:
	return 7 if big else 5


## Puff i of a blast at time k: {pos, r, heat}, or {} before it starts / after it is gone.
static func _puff(v: int, big: bool, i: int, k: float) -> Dictionary:
	var s := REF
	var delay := i * (0.05 if big else 0.06)
	if k < delay:
		return {}
	var kk := (k - delay) / (1.0 - delay)
	if kk > 0.92:
		return {}
	var reach := (0.0 if i == 0 else s * (0.25 + 0.35 * _rnd(v, i))) * (1.25 if big else 1.0)
	var off := Vector2.from_angle(_rnd(v, i + 40) * TAU) * reach + Vector2(0, -s * 0.25 * kk)
	var grow := 1.0 - pow(1.0 - minf(kk * 3.0, 1.0), 2.0)
	var shrink := 1.0 - smoothstep(0.4, 0.92, kk) * 0.9
	var r := maxf(s * (0.36 + 0.16 * _rnd(v, i + 80)) * (0.4 + 0.6 * grow) * shrink, 0.5)
	return {"pos": off, "r": r, "heat": clampf(kk * 3.6, 0.0, 3.4)}


## Fire ramp sampled smoothly (0 = white-hot .. 5 = ember).
static func _fire(heat: float) -> Color:
	var f: Array = HdStyle.FIRE
	var i := clampi(int(heat), 0, f.size() - 2)
	return f[i].lerp(f[i + 1], clampf(heat - i, 0.0, 1.0))


func _draw_halo(ci: CanvasItem) -> void:
	var k := clampf(_t / duration, 0.0, 0.999)
	if _is_spark():
		HdDraw.glow(ci, Vector2.ZERO, minf(size * 1.8, HdStyle.HALO_MAX), _accent()[1], HdStyle.GLOW_BURST * (1.0 - k))
	else:
		HdDraw.glow(ci, Vector2.ZERO, minf(size * 1.5, HdStyle.HALO_MAX), HdStyle.FIRE[2], HdStyle.GLOW_BURST * (1.0 - k) * (1.0 - k))
