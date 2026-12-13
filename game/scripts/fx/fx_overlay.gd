extends Node2D
## HD effects overlaid on a player figure (sprite_visual.gd): the charge aura around the
## body and the charge light on the fist. A seam so the figure code (track T9) and the
## effects (track T3) never edit the same function: sprite_visual.gd only creates this
## node and calls update_charge() / draw_fist(); everything about the look lives here.
## Charge aura strips without an HD painter (HdFx.PAINTED) keep the 1x sprite, which
## sprite_visual.gd still owns.

const HdFx = preload("res://scripts/fx/hd_fx.gd")
const HdDraw = preload("res://scripts/hd/hd_draw.gd")
const HdStyle = preload("res://scripts/hd/hd_style.gd")

var _aura: Node2D


func _ready() -> void:
	_aura = HdFx.new()
	_aura.visible = false
	add_child(_aura)


## True when this overlay paints `strip` (sprite_visual then hides its 1x aura sprite).
static func paints(strip: String) -> bool:
	return HdFx.paints(strip)


## Called every frame with the held charge's aura strip ("" when not charging), the
## level (0 none, 1 mid, 2 full), the animation clock and the body centre.
func update_charge(strip: String, charge: int, anim_time: float, centre: Vector2) -> void:
	var on := charge > 0 and HdFx.paints(strip)
	_aura.visible = on
	if on:
		# The aura is painted for a body whose feet are AURA_FEET below its centre; the
		# figure's feet are at y = 0, so it is scaled to reach them (heroes stand 48
		# units tall, the others about 32), a little less across than up.
		var sy := clampf(-centre.y / HdFx.AURA_FEET, 0.6, 2.0)
		_aura.position = centre
		_aura.scale = Vector2(lerpf(1.0, sy, 0.6), sy)
		_aura.strip = strip
		_aura.set_time(anim_time)


## Charge light on the fist at `at` (on the figure's _front layer `ci`): a small energy
## hex with a white heart, a halo, and at full charge a turning glint. `frame_n` is the
## figure's frame counter (it trembles with the held charge).
func draw_fist(ci: CanvasItem, at: Vector2, cc: Color, charge: int, frame_n: int) -> void:
	var rr := 1.5 + (frame_n % 3) * 0.5
	HdDraw.glow(ci, at, rr * 3.2, cc, HdStyle.GLOW_SHOT * 0.7)
	var ramp := [cc.darkened(0.3), cc, cc.lightened(0.45), Color.WHITE]
	HdDraw.cached(ci, ["fist", cc.to_rgba32(), frame_n % 3, charge >= 2, (frame_n / 2) % 8], func() -> void:
		HdDraw.energy(null, HdDraw.ngon(Vector2.ZERO, rr, 6, (frame_n / 2) % 8 * 0.13), ramp, rr, Vector2.ZERO, 0.6)
		if charge >= 2:
			HdDraw.star(null, Vector2.ZERO, rr * 2.4, 0.4, Color(cc.lightened(0.6), 0.9), (frame_n / 2) % 8 * 0.3),
		Transform2D(0.0, at))
