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
## Additive front layer (rule E1: everything translucent is additive).
var _add: Node2D


static func paints(name: String) -> bool:
	return name in PAINTED


func _ready() -> void:
	_halo = HdDraw.glow_layer(self, _draw_halo, true)
	_add = HdDraw.glow_layer(self, _draw_add, false)


func set_progress(value: float) -> void:
	k = value
	queue_redraw()
	_halo.queue_redraw()
	_add.queue_redraw()


func set_time(value: float) -> void:
	t = value
	queue_redraw()
	_halo.queue_redraw()
	_add.queue_redraw()


func _ramp() -> Array:
	return HdStyle.AMBER if strip.ends_with("gold") else HdStyle.CYAN


## Cached frames: muzzle flashes have MUZZLE_FRAMES over their life, auras loop over
## AURA_LOOP frames at HdStyle.FX_FPS.
const MUZZLE_FRAMES := 6
const AURA_LOOP := 30
## The aura's ground ring sits this far below its centre (fx_overlay.gd scales the aura
## so this lands on the figure's feet).
const AURA_FEET := 17.5


func _draw() -> void:
	match strip:
		"muzzle", "muzzle_gold":
			var f := mini(int(k * MUZZLE_FRAMES), MUZZLE_FRAMES - 1)
			HdDraw.cached(self, [strip, f], paint_muzzle.bind(strip == "muzzle_gold", _ramp(), f))


func _draw_add(ci: CanvasItem) -> void:
	match strip:
		"muzzle", "muzzle_gold":
			var f := mini(int(k * MUZZLE_FRAMES), MUZZLE_FRAMES - 1)
			HdDraw.cached(ci, [strip + "_add", f], paint_muzzle_add.bind(strip == "muzzle_gold", _ramp(), f))
		"charge", "charge_gold":
			var f := int(t * HdStyle.FX_FPS) % AURA_LOOP
			var flick := Autoloads.flashes() and strip == "charge_gold"
			HdDraw.cached(ci, [strip, f, flick], paint_aura.bind(strip == "charge_gold", _ramp(), f, flick))


## Every [key, painter] pair (HdDraw.prewarm at stage build): both muzzles, both auras.
static func prewarm_entries() -> Array:
	var out := []
	for big in [false, true]:
		var ramp: Array = HdStyle.AMBER if big else HdStyle.CYAN
		var m := "muzzle_gold" if big else "muzzle"
		for f in MUZZLE_FRAMES:
			out.append([[m, f], paint_muzzle.bind(big, ramp, f)])
			out.append([[m + "_add", f], paint_muzzle_add.bind(big, ramp, f)])
		var c := "charge_gold" if big else "charge"
		for f in AURA_LOOP:
			for flick in ([false, true] if big else [false]):
				out.append([[c, f, flick], paint_aura.bind(big, ramp, f, flick)])
	return out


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


## Muzzle flash, opaque part, frame f of MUZZLE_FRAMES (no ink: energy): the hexagonal
## flash body with its white heart; gone in six frames.
static func paint_muzzle(big: bool, ramp: Array, f: int) -> void:
	var kk := (f + 0.5) / MUZZLE_FRAMES
	var s := 1.4 if big else 1.0
	if kk > 0.7:
		return
	var hexf := HdDraw.ngon(Vector2(1.5, 0), 3.4 * s * (1.0 - 0.35 * kk), 6, f * 0.25, Vector2(1.25, 1.0))
	HdDraw.energy(null, hexf, ramp, 3.4 * s, Vector2(2.0, 0))


## Muzzle flash, additive part: a bloom, the forward cone, raked rays and two sparks.
static func paint_muzzle_add(big: bool, ramp: Array, f: int) -> void:
	var kk := (f + 0.5) / MUZZLE_FRAMES
	var s := 1.4 if big else 1.0
	var fade := 1.0 - kk
	var grow := 0.8 + 0.5 * kk
	HdDraw.radial(null, Vector2(2, 0), 5.5 * s * grow, [[0.0, Color(ramp[2], 0.8 * fade)], [0.5, Color(ramp[1], 0.4 * fade)],
			[1.0, Color(ramp[1], 0.0)]])
	HdDraw.poly(null, PackedVector2Array([Vector2(0, -2.0 * s), Vector2(13.0 * s * grow, 0), Vector2(0, 2.0 * s)]),
			Color(ramp[2], fade), 0.8)
	for a in [-0.5, 0.5, -1.15, 1.15]:
		var d := Vector2.from_angle(a)
		var len := (8.0 if absf(a) < 1.0 else 5.0) * s * grow
		HdDraw.streak(null, d * 2.0, d * len, 1.1 * s, Color(ramp[2], fade), Color(ramp[3], fade))
	if kk > 0.7:
		HdDraw.radial(null, Vector2(1.5, 0), 3.0 * s, [[0.0, Color(ramp[3], fade)], [1.0, Color(ramp[2], 0.0)]])
	for i in 2:
		var p := Vector2(5.0 + kk * 9.0 + i * 3.0, (i * 2 - 1) * (1.0 + kk * 3.0)) * s
		HdDraw.poly(null, HdDraw.ngon(p, 0.6 * s, 4), Color(ramp[3], fade))


## Charge aura around the body (about 36 x 36 units), frame f of AURA_LOOP, all on the
## additive layer: a ground glow at the feet that pulses with the charge level, two
## counter-rotating layered rings (soft wide band + bright inner edge + a comet head),
## bright motes drawn into the core, particles rising off the ground ring, and at full
## charge (big) side flares and a crown glint (`flick`: off with "reduce flashes").
static func paint_aura(big: bool, ramp: Array, f: int, flick: bool) -> void:
	# Every motion completes a whole number of cycles per loop (1 s), so it loops seamlessly.
	var ph := float(f) / AURA_LOOP
	var lvl := 2.0 if big else 1.0
	# Ground glow: mid charge pulses twice a second, full charge four times and brighter.
	var pulse := 0.5 + 0.5 * cos(ph * TAU * (4.0 if big else 2.0))
	var ga := (0.5 if big else 0.32) + (0.3 if big else 0.18) * pulse
	HdDraw.radial(null, Vector2(0, AURA_FEET), 13.0 + 2.0 * lvl, [[0.0, Color(ramp[2], ga)], [0.45, Color(ramp[1], ga * 0.55)],
			[1.0, Color(ramp[1], 0.0)]], Vector2(1.0, 0.22))
	var gr := HdDraw.arc_pts(Vector2(0, AURA_FEET - 0.5), 12.0 + lvl, 2.8, 0.0, TAU, 0.0, 40)
	HdDraw.strip(null, gr, 1.4, Color(ramp[1], 0.35 + 0.25 * pulse), true)
	HdDraw.strip(null, HdDraw.arc_pts(Vector2(0, AURA_FEET - 0.5), 12.0 + lvl, 2.8, 0.15, PI - 0.15, 0.0, 20), 0.5,
			Color(ramp[3], 0.7 + 0.3 * pulse))
	# Two rings turning opposite ways round the body: each a soft wide band, a bright
	# inner edge broken into three arcs (so the turning reads), and a comet head.
	for o in 2:
		var sgn := 1.0 if o == 0 else -1.0
		var tilt := 0.32 * sgn
		var rx := 12.5 if o == 0 else 10.0
		var ry := 18.0 if o == 0 else 15.0
		var spin := ph * TAU * lvl * sgn + o * PI
		HdDraw.strip(null, HdDraw.arc_pts(Vector2.ZERO, rx, ry, 0.0, TAU, tilt, 48), 2.4 if big else 1.8,
				Color(ramp[1], 0.28 if big else 0.2), true, 0.6)
		for seg in 3:
			var a0 := spin + seg * TAU / 3.0
			HdDraw.strip(null, HdDraw.arc_pts(Vector2.ZERO, rx - 0.5, ry - 0.5, a0, a0 + 1.1, tilt, 12), 0.5,
					Color(ramp[3], 0.85))
		var head := spin + 1.1
		var pts := PackedVector2Array()
		for j in 14:
			var a := head - (13 - j) * 0.13 * sgn
			pts.append(Vector2(cos(a) * rx, sin(a) * ry).rotated(tilt))
		HdDraw.trail(null, pts, 2.0 if big else 1.5, Color(ramp[2], 1.0))
		HdDraw.radial(null, pts[13], 1.6, [[0.0, ramp[3]], [0.5, Color(ramp[2], 0.8)], [1.0, Color(ramp[1], 0.0)]])
	# Motes converging on the core.
	var n := 10 if big else 7
	for i in n:
		var p0 := fmod(ph * lvl + i / float(n), 1.0)
		var ang := i * 2.39996 + ph * TAU
		var r := lerpf(19.0, 3.0, p0 * p0)
		var p := Vector2(cos(ang) * r * 0.8, sin(ang) * r)
		HdDraw.streak(null, p * (1.0 + 0.35 * (1.0 - p0)), p, 0.7 + p0 * 0.8, Color(ramp[2], 0.5 + 0.5 * p0),
				Color(ramp[3], p0))
	# Particles rising off the ground ring: bright hex sparks with a short streak.
	var m := 9 if big else 6
	for i in m:
		var p1 := fmod(ph * lvl + i / float(m), 1.0)
		var x := sin(i * 2.1) * 10.0 + sin(ph * TAU + i) * 1.2
		var y := lerpf(AURA_FEET - 1.5, -16.0, p1)
		var a := 1.0 - p1 * p1
		HdDraw.streak(null, Vector2(x, y + 4.5), Vector2(x, y), 1.0, Color(ramp[2], a), Color(ramp[3], a))
		HdDraw.poly(null, HdDraw.ngon(Vector2(x, y), 0.75, 4), Color(ramp[3], a))
	if big:
		for i in 4:
			var p2 := fmod(ph * 2.0 + i * 0.25, 1.0)
			var x := (-12.0 if i % 2 == 0 else 12.0) + sin(ph * TAU * 2.0 + i) * 1.5
			var y := lerpf(AURA_FEET - 1.5, -18.0, p2)
			HdDraw.streak(null, Vector2(x, y + 9.0), Vector2(x, y), 1.6, Color(ramp[2], 1.0 - p2), Color(ramp[3], 1.0 - p2))
		if flick and f % 4 < 2:
			HdDraw.star(null, Vector2(sin(ph * TAU) * 8.0, -15.0), 3.4, 0.6, ramp[3], ph * TAU)
