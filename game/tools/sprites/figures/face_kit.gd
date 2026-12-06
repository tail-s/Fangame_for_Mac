extends RefCounted
## Face of the 32-bit era hero art, drawn with HdRaster: three-quarter view facing
## right with BOTH eyes visible (the near one large, the far one narrower by the nose
## side contour), tall sharp eyes under a heavy dark upper lid that slopes down to
## the nose, an iris in the character's colour with a darker ring and a white
## highlight, a little white of the eye, a small nose shadow, a short firm mouth and
## a pointed chin. Skin is two cel tones: base, and one shadow along the jaw and
## under the brow / hair.
##
## The kit draws only the face. The caller draws what is behind it first (helmet
## shell, hair mass), then the face, then whatever overlaps it (brow rim, bangs,
## cheek plates). Everything is placed from one point, `at`: the bridge of the nose
## between the eyes, at eye height, in the raster's design units. Face-space
## coordinates below are design units at scale 1 (x towards the nose, y down); the
## face is about 9.4 wide and 9.4 tall, the chin 4.9 under `at`.
##
##   FaceKit.anchors(at, opts)     points to hang a helmet / hair on (see ANCHORS)
##   FaceKit.outline(at, opts)     the skin outline
##   FaceKit.draw(r, at, opts)     the whole face; returns the anchors
##
## Options (all optional):
##   scale        float   size factor (1.0)
##   skin         Array   [line, shadow, base, light] hex or Color
##   iris         Array   [ring, colour, glow] hex or Color
##   white        Array   [white, shaded white]
##   lash         Color   upper lid colour
##   scowl        float   how far the upper lids sink from the outer to the inner
##                        corner (0.8; 0 = level, calm eyes)
##   eye_w, eye_h float   eye size factors (1.0)
##   far_w        float   extra width factor of the far eye (1.0; below 1 turns the
##                        face further away from the viewer)
##   near_at      Vector2 offset of the near eye from its place (Vector2.ZERO; + x moves
##                        it towards the nose, for a face whose near side a helmet hides)
##   lid          float   upper lid thickness (1.0)
##   look         Vector2 iris offset in eye half-sizes (0.15, 0.1)
##   brows        Color / null   draws eyebrows in this colour (null: hidden by a rim)
##   top          float   y of the top edge of the skin (-4.5)
##   shadow       PackedVector2Array / null   cast shadow of the brow or hair in the
##                        raster's design units, clipped to the skin; null uses a
##                        band `shadow_y` deep ([left, right] face-space y, default
##                        [-1.5, -1.7])
##   mouth        float   curve of the mouth: 0 firm, + smile, - frown (0.0)
##   window       PackedVector2Array / null   the opening the face shows through
##                        (raster design units): the whole face is clipped to it, so
##                        the skin can end exactly under a V rim or a jagged hairline.
##                        Hide the window's edge under the rim / hair drawn next.

const HdRaster = preload("res://tools/sprites/hd_raster.gd")

const DEFAULTS := {
	"scale": 1.0,
	"skin": ["5e3226", "c48a6a", "e8b48c", "ffd8b8"],
	"iris": ["0c3a48", "1d8fa0", "3de0ee"],
	"white": ["f6f8ff", "aab6d6"],
	"lash": "10102a",
	"scowl": 0.8,
	"eye_w": 1.0,
	"eye_h": 1.0,
	"far_w": 1.0,
	"near_at": Vector2.ZERO,
	"lid": 1.0,
	"look": Vector2(0.15, 0.1),
	"brows": null,
	"top": -4.5,
	"shadow": null,
	"shadow_y": [-1.5, -1.7],
	"mouth": 0.0,
	"window": null,
}

## Face-space points returned by anchors(), already moved to `at` and scaled.
##   chin       tip of the chin
##   jaw        jaw corner under the ear
##   ear        where the ear / ear piece sits (front edge)
##   temple     top of the near side of the face
##   brow_far   far end of the brow (the forehead contour on the nose side)
##   bridge     `at` itself
##   eye_near, eye_far   eye centres
##   mouth      middle of the mouth
const ANCHORS := {
	"chin": Vector2(1.5, 4.9), "jaw": Vector2(-4.3, 1.6), "ear": Vector2(-5.3, -0.6),
	"temple": Vector2(-5.6, -3.0), "brow_far": Vector2(3.75, -2.2), "bridge": Vector2(0.0, 0.0),
	"eye_near": Vector2(-2.0, 0.0), "eye_far": Vector2(2.25, 0.0), "mouth": Vector2(1.2, 3.2),
}

## Half sizes of the eyes at scale 1.
const EYE_NEAR := Vector2(1.5, 1.7)
const EYE_FAR := Vector2(0.95, 1.65)


static func _opts(opts: Dictionary) -> Dictionary:
	var o := DEFAULTS.duplicate()
	for k in opts:
		o[k] = opts[k]
	return o


static func _col(c) -> Color:
	return c if typeof(c) == TYPE_COLOR else Color(c as String)


static func anchors(at: Vector2, opts := {}) -> Dictionary:
	var s: float = opts.get("scale", 1.0)
	var out := {}
	for k in ANCHORS:
		out[k] = at + (ANCHORS[k] as Vector2) * s
	return out


## Skin outline (closed, clockwise on screen), in the raster's design units.
static func outline(at: Vector2, opts := {}) -> PackedVector2Array:
	var s: float = opts.get("scale", 1.0)
	var top: float = opts.get("top", -4.5)
	var pts := [
		[-5.6, top, 1], [3.3, top, 1],
		[3.75, -2.2], [3.5, -0.3], [3.72, 1.2], [3.25, 2.8], [2.45, 4.1],
		[1.5, 4.9, 1],
		[0.3, 4.45], [-2.2, 3.25], [-4.3, 1.6], [-5.3, -0.6],
	]
	var sm := HdRaster.smooth(pts, true, 5)
	var out := PackedVector2Array()
	for p in sm:
		out.append(at + p * s)
	return out


## Outline of one eye opening: a tall trapezoid with a sloping top, narrower and
## rounded at the bottom. `inner` is +1 when the nose is on the +x side of the eye
## (near eye) and -1 for the far eye; a, b are the half sizes.
static func _eye_shape(c: Vector2, a: float, b: float, inner: float, scowl: float) -> PackedVector2Array:
	var pts := [
		Vector3(-inner * a, -b - scowl * 0.35, 1),
		Vector3(inner * a * 0.95, -b + scowl * 0.65, 1),
		Vector3(inner * a * 0.93, b * 0.3, 0),
		Vector3(inner * a * 0.5, b * 0.93, 0),
		Vector3(-inner * a * 0.4, b, 0),
		Vector3(-inner * a * 0.9, b * 0.5, 0),
		Vector3(-inner * a * 1.03, -b * 0.3, 0),
	]
	var sm := HdRaster.smooth(pts, true, 5)
	var out := PackedVector2Array()
	for p in sm:
		out.append(c + p)
	return out


static func _eye(r: HdRaster, c: Vector2, half: Vector2, inner: float, o: Dictionary, s: float) -> void:
	var a: float = half.x * float(o.eye_w) * s
	var b: float = half.y * float(o.eye_h) * s
	var scowl: float = float(o.scowl) * s * half.x / EYE_NEAR.x
	var lash := _col(o.lash)
	var white := _col(o.white[0])
	var white_sh := _col(o.white[1])
	var ring := _col(o.iris[0])
	var iris := _col(o.iris[1])
	var glow := _col(o.iris[2])
	var look: Vector2 = o.look
	var shape := _eye_shape(c, a, b, inner, scowl)
	var p_out := c + Vector2(-inner * a, -b - scowl * 0.35)
	var p_in := c + Vector2(inner * a * 0.95, -b + scowl * 0.65)
	var slope := (p_in - p_out) / maxf(absf(p_in.x - p_out.x), 0.001)
	# The white, its upper part shaded by the lid (the shade follows the lid's slope).
	r.flat(shape, white)
	r.clip(shape)
	var drop := Vector2(0, b * 0.62)
	r.flat(PackedVector2Array([p_out - slope * a - Vector2(0, b), p_in + slope * a - Vector2(0, b),
			p_in + slope * a + drop, p_out - slope * a + drop]), white_sh)
	# Iris: dark ring, colour, a lighter crescent at the bottom; the pupil and the
	# part under the lid are dark; one white highlight towards the light.
	var ic := c + Vector2(look.x * a, look.y * b)
	var irx := a * 0.62
	var iry := b * 0.86
	var ring_w := minf(0.26 * s, irx * 0.3)
	r.flat(r.ellipse_points(ic, irx, iry), ring)
	r.flat(r.ellipse_points(ic + Vector2(0, ring_w * 0.3), irx - ring_w, iry - ring_w * 1.1), iris)
	r.flat(r.ellipse_points(ic + Vector2(0, iry * 0.55), (irx - ring_w) * 0.8, iry * 0.3), glow)
	r.flat(PackedVector2Array([p_out - slope * a - Vector2(0, b), p_in + slope * a - Vector2(0, b),
			p_in + slope * a + Vector2(0, b * 0.42), p_out - slope * a + Vector2(0, b * 0.42)]), ring,
			{"alpha": 0.8})
	r.flat(r.ellipse_points(ic + Vector2(0, iry * 0.05), irx * 0.38, iry * 0.34), ring)
	r.dot(ic + Vector2(irx * 0.35, -iry * 0.28), Color.WHITE, maxf(0.3 * s, irx * 0.3))
	r.dot(ic + Vector2(-irx * 0.4, iry * 0.48), Color.WHITE, 0.15 * s, {"alpha": 0.8})
	r.unclip()
	# Lower lid: a thin line under the eye, and a lash line down the outer side.
	r.stroke(PackedVector2Array([c + Vector2(-inner * a * 0.9, b * 0.5), c + Vector2(-inner * a * 0.4, b * 1.0),
			c + Vector2(inner * a * 0.5, b * 0.93)]), [0.2 * s, 0.24 * s, 0.12 * s], _col(o.skin[0]))
	r.stroke(PackedVector2Array([p_out + Vector2(0, 0.2 * s), c + Vector2(-inner * a * 1.03, -b * 0.3),
			c + Vector2(-inner * a * 0.9, b * 0.5)]), [0.4 * s, 0.3 * s, 0.14 * s], lash)
	# Upper lid: a heavy bar sloping down to the nose, pointed past the outer corner.
	var lid: float = float(o.lid) * s
	r.flat(PackedVector2Array([
		p_out + Vector2(-inner * 0.65 * s, 0.3 * s),
		p_out + Vector2(-inner * 0.1 * s, -lid * 0.6),
		p_in + Vector2(inner * 0.1 * s, -lid * 0.5),
		p_in + Vector2(inner * 0.14 * s, lid * 0.5),
		p_in.lerp(p_out, 0.3) + Vector2(0, lid * 0.3),
		p_out + Vector2(0, lid * 0.4),
	]), lash)
	# Eyebrow, if it shows.
	if o.brows != null:
		var bc := _col(o.brows)
		var up := Vector2(0, -lid * 0.6 - 0.95 * s)
		r.stroke(PackedVector2Array([p_out + up + Vector2(-inner * 0.3 * s, 0.1 * s), p_out.lerp(p_in, 0.5) + up,
				p_in + up + Vector2(inner * 0.1 * s, 0.2 * s)]), [0.2 * s, 0.5 * s, 0.42 * s], bc)


## Draws the face; returns anchors(at, opts).
static func draw(r: HdRaster, at: Vector2, opts := {}) -> Dictionary:
	var o := _opts(opts)
	var s: float = o.scale
	var P := func(x: float, y: float) -> Vector2: return at + Vector2(x, y) * s
	var c_line := _col(o.skin[0])
	var c_shadow := _col(o.skin[1])
	var c_base := _col(o.skin[2])
	var c_light := _col(o.skin[3])
	var shape := outline(at, o)
	var window = o.window
	if window != null:
		r.clip(window)
	# Skin: base tone with the shadow band along the jaw and the ear side.
	r.poly(shape, [c_line, c_shadow, c_base, c_base, c_base],
			{"shade": 2.0, "spec": false, "shadow_w": 0.95 * s, "line_w": 0.5 * s, "outline": true})
	r.clip(shape)
	# Shadow cast by the brow rim or the hair.
	var sh = o.shadow
	if sh == null:
		var sy: Array = o.shadow_y
		sh = PackedVector2Array([P.call(-7.0, -7.0), P.call(6.0, -7.0), P.call(6.0, sy[1]), P.call(-7.0, sy[0])])
	r.flat(sh, c_shadow)
	# Rim light on the cheek that faces the light.
	r.stroke(PackedVector2Array([P.call(3.05, 1.0), P.call(3.2, 1.8), P.call(2.9, 2.7)]),
			[0.2 * s, 0.5 * s, 0.2 * s], c_light)
	# Nose: a small shadow wedge on the side away from the light, a tick under the tip.
	r.flat(PackedVector2Array([P.call(0.95, 0.7), P.call(1.75, 1.95), P.call(0.85, 1.9)]), c_shadow)
	r.stroke(PackedVector2Array([P.call(1.15, 2.08), P.call(1.75, 2.02)]), 0.26 * s, c_line, {"alpha": 0.85})
	# Mouth: short and firm, with a touch of shadow under the lip.
	var m: float = o.mouth
	r.stroke(PackedVector2Array([P.call(0.25, 3.26 - m * 0.3), P.call(1.2, 3.3 + m * 0.2), P.call(2.2, 3.12 - m * 0.3)]),
			[0.26 * s, 0.5 * s, 0.26 * s], c_line)
	r.stroke(PackedVector2Array([P.call(0.9, 3.92), P.call(1.6, 3.88)]), 0.3 * s, c_shadow)
	r.unclip()
	var near_at: Vector2 = o.near_at
	_eye(r, P.call(ANCHORS.eye_near.x + near_at.x, ANCHORS.eye_near.y + near_at.y), EYE_NEAR, 1.0, o, s)
	_eye(r, P.call(ANCHORS.eye_far.x, ANCHORS.eye_far.y), Vector2(EYE_FAR.x * float(o.far_w), EYE_FAR.y), -1.0, o, s)
	if window != null:
		r.unclip()
	return anchors(at, o)
