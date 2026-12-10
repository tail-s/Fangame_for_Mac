extends Node2D
## Short-lived burst used for hits, enemy deaths and the player's death.
## Drawn with the HD kit (scripts/hd/hd_draw.gd) to the energy rule (HD_WORLD.md §2.6:
## fire is energy, no ink). Small bursts (size <= 7) are a hit spark; larger ones are a
## white-hot flash, a cluster of soft-edged fire puffs cooling from white to ember
## through HdStyle.FIRE, a shock ring, debris sparks and a rising smoke ramp. Every frame
## is a cached mesh (FRAMES over the life, 3 variants), built at REF size and scaled.
## z_index 20 lifts it out of the enemy CanvasGroup's buffer, so pixel_shade never
## touches it (even when an enemy spawns it there): it carries its own outline.

const Autoloads = preload("res://scripts/core/autoloads.gd")
const HdDraw = preload("res://scripts/hd/hd_draw.gd")
const HdStyle = preload("res://scripts/hd/hd_style.gd")

## Fire ramp, hot to cold.
const FIRE := [Color("fffbea"), Color("ffe08a"), Color("f0b84a"), Color("e0782e"), Color("b0402e"),
		Color("5c2a40")]
const SMOKE := Color("46506e")
const DEBRIS_BIG := Color("00b8be")

var big := false
var size := 12.0
var duration := 0.35
## Optional colour for hit sparks and debris (the shot's colour); alpha 0 = amber.
var tint := Color(0, 0, 0, 0)
var _t := 0.0
var _seed := 0
var _halo: Node2D


func _ready() -> void:
	z_index = 20
	if big:
		size = 30.0
		duration = 0.9
		Autoloads.sfx("big_explosion")
	_seed = hash(Vector2i(position.round()))
	_halo = HdDraw.glow_layer(self, _draw_halo, true)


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


func _draw() -> void:
	var k := clampf(_t / duration, 0.0, 0.999)
	_halo.queue_redraw()
	var f := int(k * FRAMES)
	var v := _seed % 3
	var tones := _accent()
	var tk: int = (tones[2] as Color).to_rgba32()
	if size <= 7.0 and not big:
		HdDraw.cached(self, ["xspark", tk, v, int(size * 4.0), f], paint_spark.bind(tones, v, size, f))
	else:
		var sc := size / REF
		HdDraw.cached(self, ["xblast", tk, v, big, f], paint_blast.bind(tones, v, big, f),
				Transform2D(0.0, Vector2(sc, sc), 0.0, Vector2.ZERO))


static func _rnd(v: int, n: int) -> float:
	return float(posmod(hash(v * 977 + n * 7919), 1000)) / 1000.0


func _accent() -> Array:
	if tint.a > 0.0:
		return [Color.WHITE, tint.lightened(0.45), tint, tint.darkened(0.4)]
	return [FIRE[0], FIRE[1], FIRE[2], FIRE[3]]


## Hit-spark burst: hex flash with a white heart, a ring, six hot-headed streaks.
static func paint_spark(tones: Array, v: int, s: float, f: int) -> void:
	var k := (f + 0.5) / FRAMES
	if k < 0.3:
		var fl := 1.0 - k / 0.3
		HdDraw.disc(null, Vector2.ZERO, s * 0.9, Color(tones[2], 0.45 * fl), s * 0.4)
		HdDraw.energy(null, HdDraw.ngon(Vector2.ZERO, s * 0.45 * (0.6 + fl), 6, v * 0.5),
				[tones[3], tones[2], tones[1], tones[0]], s * 0.45, Vector2.ZERO, 0.0)
		HdDraw.star(null, Vector2.ZERO, s * (1.0 + 0.6 * (1.0 - fl)), 0.7, Color(tones[0], fl), PI * 0.25)
	var kr := clampf((k - 0.1) / 0.6, 0.0, 1.0)
	if kr > 0.0 and kr < 1.0:
		HdDraw.ring(null, Vector2.ZERO, s * (0.5 + 0.9 * kr), 0.6 * (1.0 - kr) + 0.2, Color(tones[1], 1.0 - kr))
	for i in 6:
		var d := Vector2.from_angle(i * TAU / 6.0 + _rnd(v, i) * 0.6)
		var r := s * (0.4 + 1.1 * k)
		HdDraw.streak(null, d * r * 0.55, d * r, 0.9 * (1.0 - k) + 0.2, Color(tones[2 if i % 2 == 0 else 1], 1.0 - k * k),
				Color(tones[0], 1.0 - k))


## Fireball at REF size, frame f: smoke behind (dark violet-grey ramp, lit tops, soft
## edges), soft fire puffs (body, lit upper-left, hot heart) cooling through FIRE, the
## opening flash, a thinning shock ring, debris sparks arcing out, late embers.
static func paint_blast(tones: Array, v: int, big: bool, f: int) -> void:
	var k := (f + 0.5) / FRAMES
	var s := REF
	var fire: Array = HdStyle.FIRE
	var n := 7 if big else 5
	# Smoke: rises and spreads after the first third, three tones, soft.
	if k > 0.3:
		var sk := (k - 0.3) / 0.7
		for i in (4 if big else 3):
			var p := Vector2((_rnd(v, i + 120) - 0.5) * s * 1.1, -s * (0.25 + 0.7 * sk) - i * 2.5)
			var r := s * (0.26 + 0.24 * sk) * (0.8 + 0.4 * _rnd(v, i + 140))
			var a := 0.75 * minf(sk * 4.0, 1.0) * (1.0 - sk * sk)
			HdDraw.disc(null, p, r * 0.8, Color(HdStyle.SMOKE.darkened(0.3), a), r * 0.55)
			HdDraw.disc(null, p + Vector2(-0.2, -0.25) * r, r * 0.55, Color(HdStyle.SMOKE, a), r * 0.4)
			HdDraw.disc(null, p + Vector2(-0.35, -0.45) * r, r * 0.28, Color(HdStyle.SMOKE.lightened(0.3), a * 0.8), r * 0.3)
	# Fire puffs.
	for i in n:
		var delay := i * (0.05 if big else 0.07)
		if k < delay:
			continue
		var kk := (k - delay) / (1.0 - delay)
		var reach := (0.0 if i == 0 else s * (0.25 + 0.35 * _rnd(v, i))) * (1.25 if big else 1.0)
		var off := Vector2.from_angle(_rnd(v, i + 40) * TAU) * reach + Vector2(0, -s * 0.2 * kk)
		var grow := 1.0 - pow(1.0 - minf(kk * 2.5, 1.0), 2.0)
		var shrink := 1.0 - smoothstep(0.45, 1.0, kk) * 0.85
		var r := maxf(s * (0.34 + 0.16 * _rnd(v, i + 80)) * (0.45 + 0.55 * grow) * shrink, 0.6)
		var heat := clampf(kk * 4.2, 0.0, 3.6)
		var fade := 1.0 - smoothstep(0.75, 1.0, kk)
		# Soft light around the puff in its own body tone (never a darker rim), body,
		# lit upper-left lobe, white-hot heart while it is young.
		HdDraw.disc(null, off, r * 0.9, Color(_fire(heat + 1.3), 0.45 * fade), r * 0.55)
		HdDraw.disc(null, off, r, Color(_fire(heat + 1.4), fade), 0.35)
		HdDraw.disc(null, off + Vector2(-0.2, -0.22) * r, r * 0.66, Color(_fire(heat + 0.7), fade), r * 0.25)
		if heat < 3.0:
			HdDraw.disc(null, off + Vector2(-0.28, -0.3) * r, r * 0.36, Color(_fire(heat), fade), r * 0.25)
	# Opening flash: white heart, yellow haze, a four-point star.
	if k < 0.16:
		var fl := 1.0 - k / 0.16
		HdDraw.disc(null, Vector2.ZERO, s * 0.75, Color(fire[1], 0.6 * fl), s * 0.35)
		HdDraw.disc(null, Vector2.ZERO, s * 0.36, Color(fire[0], fl), s * 0.12)
		HdDraw.star(null, Vector2.ZERO, s * 1.3, s * 0.1, Color(fire[0], fl), PI * 0.25)
	# Shock ring.
	if k < 0.42:
		var kr := k / 0.42
		var rr := s * (0.55 + 0.75 * kr)
		HdDraw.ring(null, Vector2.ZERO, rr, 3.0 * (1.0 - kr) + 0.6, Color(fire[2], 0.3 * (1.0 - kr)))
		HdDraw.ring(null, Vector2.ZERO, rr, 0.9 * (1.0 - kr) + 0.25, Color(fire[0], 1.0 - kr))
	# Debris sparks (hot heads), then embers.
	if k < 0.9:
		var m := 9 if big else 6
		var ease := 1.0 - pow(1.0 - k, 2.0)
		for j in m:
			var dir := Vector2.from_angle(_rnd(v, j + 200) * TAU)
			var reach := s * (0.5 + (1.1 + 0.6 * _rnd(v, j + 240)) * ease)
			var p := dir * reach + Vector2(0, s * 0.5 * k * k)
			if k < 0.5:
				HdDraw.streak(null, p - dir * 4.5, p, 1.5, Color(tones[2], 1.0), Color(tones[0], 1.0))
			elif (j + f) % 3 != 0:
				HdDraw.poly(null, HdDraw.ngon(p, 0.55, 4, PI * 0.25), Color(fire[2], 1.0 - k))


## Fire ramp sampled smoothly (0 = white-hot .. 5 = ember).
static func _fire(heat: float) -> Color:
	var f: Array = HdStyle.FIRE
	var i := clampi(int(heat), 0, f.size() - 2)
	return f[i].lerp(f[i + 1], clampf(heat - i, 0.0, 1.0))


func _draw_halo(ci: CanvasItem) -> void:
	var k := clampf(_t / duration, 0.0, 0.999)
	if size <= 7.0 and not big:
		HdDraw.glow(ci, Vector2.ZERO, minf(size * 1.8, HdStyle.HALO_MAX), _accent()[1], HdStyle.GLOW_BURST * (1.0 - k))
	else:
		HdDraw.glow(ci, Vector2.ZERO, minf(size * 1.4, HdStyle.HALO_MAX), HdStyle.FIRE[2], HdStyle.GLOW_BURST * (1.0 - k) * (1.0 - k))
