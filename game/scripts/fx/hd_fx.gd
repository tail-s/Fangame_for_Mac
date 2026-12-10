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


func _draw() -> void:
	match strip:
		"muzzle", "muzzle_gold":
			_muzzle(strip == "muzzle_gold")
		"charge", "charge_gold":
			_aura(strip == "charge_gold")


func _draw_halo(ci: CanvasItem) -> void:
	var ramp := _ramp()
	match strip:
		"muzzle", "muzzle_gold":
			var big := strip == "muzzle_gold"
			var fade := 1.0 - k
			HdDraw.glow(ci, Vector2(2, 0), (9.0 if big else 6.0) * (0.7 + 0.5 * k), ramp[1], HdStyle.GLOW_SHOT * fade)
			HdDraw.glow_line(ci, Vector2(0, 0), Vector2(14.0 if big else 9.0, 0), 3.0, ramp[2], 0.5 * fade)
		"charge", "charge_gold":
			var big := strip == "charge_gold"
			var pulse := 0.5 + 0.5 * sin(t * (16.0 if big else 10.0))
			HdDraw.glow(ci, Vector2.ZERO, 20.0 if big else 16.0, ramp[1], (0.3 if big else 0.2) + 0.12 * pulse)


## Muzzle flash: a forward-stretched star with a hot core and a few rays, gone in three
## frames (the first is the brightest).
func _muzzle(big: bool) -> void:
	var ramp := _ramp()
	var s := 1.4 if big else 1.0
	var fade := 1.0 - k
	var grow := 0.75 + 0.5 * k
	HdDraw.star(self, Vector2(1, 0), 7.5 * s * grow, 1.6 * s, Color(ramp[1], 0.85 * fade))
	# Forward lance and two raked rays.
	HdDraw.streak(self, Vector2(0, 0), Vector2(11.0 * s * grow, 0), 2.6 * s * fade + 0.4, Color(ramp[2], fade), Color(ramp[3], fade))
	for a in [-0.55, 0.55]:
		var d := Vector2.from_angle(a)
		HdDraw.streak(self, d * 2.0, d * 7.0 * s * grow, 1.2 * s, Color(ramp[1], 0.9 * fade))
	HdDraw.disc(self, Vector2(1, 0), 2.6 * s * (1.0 - 0.5 * k), Color(ramp[2], fade))
	HdDraw.disc(self, Vector2(1, 0), 1.5 * s * (1.0 - 0.5 * k), Color(ramp[3], fade))


## Charge aura around the body (about 36 x 36 units): two tilted orbits of energy
## motes drawn in toward the core, flickering rings, and at full charge rising flares.
func _aura(big: bool) -> void:
	var ramp := _ramp()
	var flick := Autoloads.flashes()
	var spin := t * (7.0 if big else 5.0)
	# Rings: two thin ellipses, slowly turning.
	for i in 2:
		var ry := 16.0 - i * 4.0
		var rx := 9.0 + i * 3.0
		var pts := PackedVector2Array()
		var a0 := spin * (1.0 if i == 0 else -0.8) + i
		for s in 17:
			var a := a0 + s * TAU * 0.6 / 16.0
			pts.append(Vector2(cos(a) * rx, sin(a) * ry))
		draw_polyline(pts, Color(ramp[2], 0.55 if big else 0.4), 0.45, true)
	# Motes converging on the core (each on its own phase).
	var n := 12 if big else 8
	for i in n:
		var ph := fmod(t * (1.8 if big else 1.4) + i / float(n), 1.0)
		var ang := i * 2.39996 + spin * 0.3
		var r := lerpf(20.0, 3.0, ph * ph)
		var p := Vector2(cos(ang) * r * 0.8, sin(ang) * r)
		var tail := p * (1.0 + 0.35 * (1.0 - ph))
		HdDraw.streak(self, tail, p, 0.8 + ph * 0.8, Color(ramp[2 if i % 2 == 0 else 3], 0.45 + 0.55 * ph))
	if big:
		# Rising flares on the sides and a sparkle crown.
		for i in 4:
			var ph := fmod(t * 2.2 + i * 0.25, 1.0)
			var x := (-11.0 if i % 2 == 0 else 11.0) + sin(t * 9.0 + i) * 1.5
			var y := lerpf(14.0, -18.0, ph)
			HdDraw.streak(self, Vector2(x, y + 7.0), Vector2(x, y), 1.4, Color(ramp[2], 0.8 * (1.0 - ph)), Color(ramp[3], 0.8 * (1.0 - ph)))
		if flick and int(t * 20.0) % 2 == 0:
			HdDraw.star(self, Vector2(sin(t * 5.0) * 8.0, -14.0), 3.0, 0.6, ramp[3])
