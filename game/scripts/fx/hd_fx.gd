extends Node2D
## HD painters for the baked effect strips (art/fx, tools/bake_fx.gd). The seam: a strip
## name listed in PAINTED is drawn here at native resolution instead of from its 1x PNG.
##   - SpriteFx (one-shot strips: muzzle flashes) keeps its texture, so code and tests
##     that identify an effect by its strip still work, hides it (self_modulate alpha 0)
##     and adds one of these as a child, fed the progress `k` (0..1) every frame;
##   - the charge aura (sprite_visual.gd) uses one of these with `looping` time `t`.
## A track converting more strips adds a painter in _draw (match on `strip`) and the name
## to PAINTED; nothing else changes. Everything is drawn around (0, 0), facing right
## (the parent mirrors it), halos on an additive child layer (HdDraw.glow_layer).

const HdDraw = preload("res://scripts/hd/hd_draw.gd")
const HdStyle = preload("res://scripts/hd/hd_style.gd")
const Autoloads = preload("res://scripts/core/autoloads.gd")

const PAINTED := ["muzzle", "muzzle_gold", "charge", "charge_gold"]

## Strip name being painted.
var strip := ""
## One-shot progress 0..1 (muzzle flashes).
var k := 0.0
## Looping clock, seconds (auras).
var t := 0.0
var _halo: Node2D


static func paints(name: String) -> bool:
	return name in PAINTED


func _ready() -> void:
	_halo = HdDraw.glow_layer(self, _draw_halo, true)


func set_progress(value: float) -> void:
	k = value
	queue_redraw()
	_halo.queue_redraw()


func set_time(value: float) -> void:
	t = value
	queue_redraw()
	_halo.queue_redraw()


func _ramp() -> Array:
	return HdStyle.AMBER if strip.ends_with("gold") else HdStyle.CYAN


## Cached frames: muzzle flashes have MUZZLE_FRAMES over their life, auras loop over
## AURA_LOOP frames at HdStyle.FX_FPS.
const MUZZLE_FRAMES := 6
const AURA_LOOP := 30


func _draw() -> void:
	match strip:
		"muzzle", "muzzle_gold":
			var f := mini(int(k * MUZZLE_FRAMES), MUZZLE_FRAMES - 1)
			HdDraw.cached(self, [strip, f], paint_muzzle.bind(strip == "muzzle_gold", _ramp(), f))
		"charge", "charge_gold":
			var f := int(t * HdStyle.FX_FPS) % AURA_LOOP
			var flick := Autoloads.flashes() and strip == "charge_gold"
			HdDraw.cached(self, [strip, f, flick], paint_aura.bind(strip == "charge_gold", _ramp(), f, flick))


func _draw_halo(ci: CanvasItem) -> void:
	var ramp := _ramp()
	match strip:
		"muzzle", "muzzle_gold":
			var big := strip == "muzzle_gold"
			var fade := 1.0 - k
			HdDraw.glow(ci, Vector2(3, 0), (9.0 if big else 6.5) * (0.8 + 0.4 * k), ramp[1], HdStyle.GLOW_SHOT * fade)
		"charge", "charge_gold":
			var big := strip == "charge_gold"
			var pulse := 0.5 + 0.5 * sin(t * (16.0 if big else 10.0))
			HdDraw.glow(ci, Vector2.ZERO, 16.0 if big else 13.0, ramp[1], (0.3 if big else 0.2) + 0.1 * pulse)


## Muzzle flash, frame f of MUZZLE_FRAMES (no ink: energy). A hexagonal flash with a
## white heart, a forward cone, raked rays and two sparks; gone in six frames.
static func paint_muzzle(big: bool, ramp: Array, f: int) -> void:
	var kk := (f + 0.5) / MUZZLE_FRAMES
	var s := 1.4 if big else 1.0
	var fade := 1.0 - kk
	var grow := 0.8 + 0.5 * kk
	HdDraw.disc(null, Vector2(2, 0), 4.8 * s * grow, Color(ramp[0], 0.5 * fade), 2.2 * s)
	HdDraw.poly(null, PackedVector2Array([Vector2(0, -2.0 * s), Vector2(13.0 * s * grow, 0), Vector2(0, 2.0 * s)]),
			Color(ramp[2], fade), 0.8)
	for a in [-0.5, 0.5, -1.15, 1.15]:
		var d := Vector2.from_angle(a)
		var len := (8.0 if absf(a) < 1.0 else 5.0) * s * grow
		HdDraw.streak(null, d * 2.0, d * len, 1.1 * s, Color(ramp[1], 0.95 * fade), Color(ramp[3], 0.8 * fade))
	var hexf := HdDraw.ngon(Vector2(1.5, 0), 3.4 * s * (1.0 - 0.35 * kk), 6, f * 0.25, Vector2(1.25, 1.0))
	HdDraw.energy(null, hexf, [Color(ramp[0], fade), Color(ramp[1], fade), Color(ramp[2], fade), Color(ramp[3], fade)],
			3.4 * s, Vector2(2.0, 0), 0.0)
	for i in 2:
		var p := Vector2(5.0 + kk * 9.0 + i * 3.0, (i * 2 - 1) * (1.0 + kk * 3.0)) * s
		HdDraw.poly(null, HdDraw.ngon(p, 0.6 * s, 4), Color(ramp[3], fade))


## Charge aura around the body (about 36 x 36 units), frame f of AURA_LOOP: a floor ring,
## two tilted orbits running round the body (ribbons, bright head), motes drawn in to
## the core, particles rising off the floor ring, and at full charge (big) side flares
## and a crown glint (`flick`: off with "reduce flashes").
static func paint_aura(big: bool, ramp: Array, f: int, flick: bool) -> void:
	# Every motion completes a whole number of cycles per loop (1 s), so it loops seamlessly.
	var ph := float(f) / AURA_LOOP
	# Floor ring: an ellipse at the feet, its front arc brighter.
	var ring := PackedVector2Array()
	for i in 33:
		var a := i * TAU / 32.0
		ring.append(Vector2(cos(a) * 12.0, 15.0 + sin(a) * 2.6))
	for i in 32:
		var front := sin(i * TAU / 32.0) > 0.0
		HdDraw.line(null, ring[i], ring[i + 1], 0.55 if front else 0.35, Color(ramp[2 if front else 1], 0.75 if front else 0.35))
	# Orbits: two ellipses tilted opposite ways, each a ribbon chasing its bright head.
	for o in 2:
		var tilt := 0.38 if o == 0 else -0.38
		var rx := 11.0 if o == 0 else 9.0
		var ry := 17.0 if o == 0 else 14.0
		var head := ph * TAU * (2.0 if big else 1.0) * (1.0 if o == 0 else -1.0) + o * PI
		var pts := PackedVector2Array()
		for j in 14:
			var a := head - (13 - j) * 0.16 * (1.0 if o == 0 else -1.0)
			pts.append(Vector2(cos(a) * rx, sin(a) * ry).rotated(tilt))
		HdDraw.trail(null, pts, 1.6 if big else 1.2, Color(ramp[2], 0.9))
		HdDraw.disc(null, pts[13], 0.9, ramp[3], 0.5)
	# Motes converging on the core.
	var n := 10 if big else 7
	for i in n:
		var p0 := fmod(ph * (2.0 if big else 1.0) + i / float(n), 1.0)
		var ang := i * 2.39996 + ph * TAU
		var r := lerpf(19.0, 3.0, p0 * p0)
		var p := Vector2(cos(ang) * r * 0.8, sin(ang) * r)
		HdDraw.streak(null, p * (1.0 + 0.35 * (1.0 - p0)), p, 0.7 + p0 * 0.8, Color(ramp[2 if i % 2 == 0 else 3], 0.4 + 0.6 * p0))
	# Particles rising off the floor ring.
	var m := 8 if big else 5
	for i in m:
		var p1 := fmod(ph + i / float(m), 1.0)
		var x := sin(i * 2.1) * 10.0 + sin(ph * TAU + i) * 1.2
		var y := lerpf(14.0, -14.0, p1)
		var a := 1.0 - p1
		HdDraw.trail(null, PackedVector2Array([Vector2(x, y + 4.0), Vector2(x, y + 2.0), Vector2(x, y)]), 1.0, Color(ramp[1], a))
		HdDraw.poly(null, HdDraw.ngon(Vector2(x, y), 0.7, 4), Color(ramp[3], a))
	if big:
		for i in 4:
			var p2 := fmod(ph * 2.0 + i * 0.25, 1.0)
			var x := (-11.5 if i % 2 == 0 else 11.5) + sin(ph * TAU * 2.0 + i) * 1.5
			var y := lerpf(14.0, -18.0, p2)
			HdDraw.streak(null, Vector2(x, y + 8.0), Vector2(x, y), 1.4, Color(ramp[2], 0.85 * (1.0 - p2)), Color(ramp[3], 0.85 * (1.0 - p2)))
		if flick and f % 4 < 2:
			HdDraw.star(null, Vector2(sin(ph * TAU) * 8.0, -15.0), 3.2, 0.6, ramp[3], ph * TAU)
