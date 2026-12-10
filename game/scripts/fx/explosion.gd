extends Node2D
## Short-lived burst used for hits, enemy deaths and the player's death.
## Drawn with the HD kit (scripts/hd/hd_draw.gd). Small bursts (size <= 7) are a hit spark; larger ones are a clustered
## fireball of lit puffs with an ink outline that cool from white to ember red,
## with flying debris, a shock ring and drifting smoke.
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


func _draw() -> void:
	var k := clampf(_t / duration, 0.0, 0.999)
	_halo.queue_redraw()
	if size <= 7.0 and not big:
		_draw_spark(k)
	else:
		_draw_blast(k)


## Deterministic 0..1 noise per explosion (never touches the global RNG).
func _rand(n: int) -> float:
	return float(posmod(hash(_seed + n * 7919), 1000)) / 1000.0


func _accent() -> Array:
	if tint.a > 0.0:
		return [Color.WHITE, tint.lightened(0.45), tint, tint.darkened(0.4)]
	return [FIRE[0], FIRE[1], FIRE[2], FIRE[3]]


## Hit spark: a star flash, then a ring and motes flying out, then fading embers.
func _draw_spark(k: float) -> void:
	var tones := _accent()
	var s := size
	if k < 0.3:
		var f := 1.0 - k / 0.3
		HdDraw.star(self, Vector2.ZERO, s * (1.0 + 0.6 * (1.0 - f)), 0.9, Color(tones[1], f))
		HdDraw.star(self, Vector2.ZERO, s * 0.7, 0.6, Color(tones[0], f), PI * 0.25)
		HdDraw.disc(self, Vector2.ZERO, 1.8 * f + 0.5, tones[0])
	var kr := clampf((k - 0.1) / 0.6, 0.0, 1.0)
	if kr > 0.0 and kr < 1.0:
		HdDraw.ring(self, Vector2.ZERO, s * (0.5 + 0.9 * kr), 0.8 * (1.0 - kr) + 0.2, Color(tones[1], 1.0 - kr))
	for i in 6:
		var d := Vector2.from_angle(i * TAU / 6.0 + _rand(i) * 0.6)
		var r := s * (0.4 + 1.1 * k)
		HdDraw.streak(self, d * r * 0.6, d * r, 0.9 * (1.0 - k) + 0.2, Color(tones[2] if i % 2 == 0 else tones[1], 1.0 - k * k))


## Fireball: clustered puffs (ink rims first, then body tones, then hot cores, so the
## cluster reads as one cloud), plus flash, shock ring, debris streaks and smoke.
func _draw_blast(k: float) -> void:
	var s := size
	var n := 8 if big else (3 if s < 11.0 else (4 if s < 16.0 else 6))
	var puffs := []
	for i in n:
		var delay := i * (0.05 if big else 0.08)
		if k < delay:
			continue
		var kk := (k - delay) / (1.0 - delay)
		var reach := (0.0 if i == 0 else s * (0.25 + 0.35 * _rand(i))) * (1.25 if big else 1.0)
		var off := Vector2.from_angle(_rand(i + 40) * TAU) * reach + Vector2(0, -s * 0.18 * kk)
		var grow := 1.0 - pow(1.0 - minf(kk * 2.5, 1.0), 2.0)
		var shrink := 1.0 - smoothstep(0.5, 1.0, kk) * 0.8
		var r := s * (0.36 + 0.16 * _rand(i + 80)) * (0.45 + 0.55 * grow) * shrink
		var heat := clampf(kk * 4.0, 0.0, 3.0)
		puffs.append({"p": off, "r": maxf(r, 0.8), "heat": heat})

	# Smoke behind the fire.
	if k > 0.35:
		var sk := (k - 0.35) / 0.65
		for i in (3 if big else 2):
			var p := Vector2((_rand(i + 120) - 0.5) * s, -s * (0.3 + 0.6 * sk) - i * 3.0)
			HdDraw.disc(self, p, s * (0.22 + 0.22 * sk), Color(HdStyle.SMOKE, 0.55 * (1.0 - sk)))
			HdDraw.disc(self, p + Vector2(-0.2, -0.25) * s * 0.2, s * (0.14 + 0.15 * sk), Color(HdStyle.SMOKE.lightened(0.15), 0.4 * (1.0 - sk)))

	for q in puffs:
		HdDraw.disc(self, q.p, q.r + HdStyle.OUTLINE, Color(HdStyle.INK, 0.9))
	for q in puffs:
		HdDraw.disc(self, q.p, q.r, _fire(q.heat + 2.0))
	for q in puffs:
		HdDraw.disc(self, q.p + Vector2(-0.18, -0.18) * q.r, q.r * 0.7, _fire(q.heat + 1.0))
	for q in puffs:
		if q.heat < 3.0:
			HdDraw.disc(self, q.p + Vector2(-0.3, -0.3) * q.r, q.r * 0.38, _fire(q.heat))

	# Opening flash.
	if k < 0.12:
		var f := 1.0 - k / 0.12
		HdDraw.disc(self, Vector2.ZERO, s * 0.55, Color(HdStyle.FIRE[1], f))
		HdDraw.disc(self, Vector2(-0.5, -0.5), s * 0.34, Color(HdStyle.FIRE[0], f))
		HdDraw.star(self, Vector2.ZERO, s * 1.2, s * 0.12, Color(HdStyle.FIRE[0], f), PI * 0.25)

	# Shock ring: thinning as it expands.
	if s >= 10.0 and k < 0.45:
		var kr := k / 0.45
		HdDraw.ring(self, Vector2.ZERO, s * (0.6 + 1.1 * kr), 1.2 * (1.0 - kr) + 0.25, Color(HdStyle.FIRE[1], 1.0 - kr * 0.6))

	# Debris: slivers early, embers later, arcing under gravity.
	if k < 0.85:
		var tones := _accent()
		var col: Color = DEBRIS_BIG if big and tint.a == 0.0 else tones[2]
		var m := 10 if big else (4 if s < 12.0 else 6)
		var ease := 1.0 - pow(1.0 - k, 2.0)
		for j in m:
			var dir := Vector2.from_angle(_rand(j + 200) * TAU)
			var reach := s * (0.5 + (1.1 + 0.6 * _rand(j + 240)) * ease)
			var p := dir * reach + Vector2(0, s * 0.5 * k * k)
			if k < 0.45:
				HdDraw.streak(self, p - dir * 3.0, p, 1.3, col, tones[0])
			elif (j + int(k * 20.0)) % 3 != 0:
				HdDraw.disc(self, p, 0.55, col)


## Fire ramp sampled smoothly (0 = white-hot .. 5 = ember).
func _fire(heat: float) -> Color:
	var f: Array = HdStyle.FIRE
	var i := clampi(int(heat), 0, f.size() - 2)
	return f[i].lerp(f[i + 1], clampf(heat - i, 0.0, 1.0))


func _draw_halo(ci: CanvasItem) -> void:
	var k := clampf(_t / duration, 0.0, 0.999)
	if size <= 7.0 and not big:
		HdDraw.glow(ci, Vector2.ZERO, size * 2.4, _accent()[1], HdStyle.GLOW_BURST * (1.0 - k))
	else:
		HdDraw.glow(ci, Vector2.ZERO, size * 1.9, HdStyle.FIRE[2], HdStyle.GLOW_BURST * (1.0 - k) * (1.0 - k))
