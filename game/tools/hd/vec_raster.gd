extends RefCounted
## HD WORLD vector rasteriser (tools only): world art authored as resolution-independent
## shapes in WORLD UNITS, baked to an Image at `density` texels per world unit
## (HdStyle.WORLD_DENSITY = 8 for tiles and devices). The sibling of
## tools/sprites/hd_raster.gd (which shades character parts); this one is a plain
## painter's-algorithm canvas for architecture and props:
##   - every shape is anti-aliased from its exact coverage (axis-aligned rects by area,
##     everything else by signed distance at the texel centre),
##   - colours blend source-over in premultiplied alpha, so translucent glass, glows
##     and shadows stack the way they do on screen,
##   - one clip at a time (a rounded rect or a polygon) multiplies every shape drawn
##     while it is set: content stays inside a silhouette, the outline outside it,
##   - fill can be a Color or a Callable(world: Vector2) -> Color (gradients, noise).
## Coordinates are world units with (0, 0) at the canvas origin; `origin` shifts them
## (atlas cells set it to the cell's top-left inside the padding).
## Typical use (see tools/hd/bake_world.gd):
##   var r := VecRaster.new(16, 16, 8)            # one 128 x 128 tile
##   r.rect(Rect2(0, 0, 16, 16), pal.fill)
##   r.rrect(Rect2(2, 2, 12, 5), 0.75, pal.dark)
##   r.line(Vector2(2, 8), Vector2(14, 8), 0.25, pal.light)
##   var img := r.image()

const BIG := 1.0e9

var density := 8.0
var w := 0
var h := 0
## World-unit offset added to every coordinate (atlas cells).
var origin := Vector2.ZERO
var _buf := PackedFloat32Array()   # premultiplied RGBA
var _clip := PackedFloat32Array()  # coverage 0..1 per texel (empty = no clip)


func _init(width_units: float, height_units: float, texels_per_unit := 8.0) -> void:
	density = texels_per_unit
	w = int(ceil(width_units * density))
	h = int(ceil(height_units * density))
	_buf.resize(w * h * 4)
	_buf.fill(0.0)


# --- output ------------------------------------------------------------------------------

## The canvas as straight-alpha RGBA8.
func image() -> Image:
	var bytes := PackedByteArray()
	bytes.resize(w * h * 4)
	for i in w * h:
		var a := _buf[i * 4 + 3]
		if a <= 0.0:
			continue
		var inv := 1.0 / a
		bytes[i * 4] = int(clampf(_buf[i * 4] * inv, 0.0, 1.0) * 255.0 + 0.5)
		bytes[i * 4 + 1] = int(clampf(_buf[i * 4 + 1] * inv, 0.0, 1.0) * 255.0 + 0.5)
		bytes[i * 4 + 2] = int(clampf(_buf[i * 4 + 2] * inv, 0.0, 1.0) * 255.0 + 0.5)
		bytes[i * 4 + 3] = int(clampf(a, 0.0, 1.0) * 255.0 + 0.5)
	return Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, bytes)


## Cuts the canvas into cells of `cell_units` world units (row-major): a multi-cell
## piece (a 2 x 2 machinery bay) authored on one canvas, packed as atlas cells.
func split(cell_units: float) -> Array:
	var c := int(round(cell_units * density))
	var img := image()
	var out := []
	for y in range(0, h, c):
		for x in range(0, w, c):
			out.append(img.get_region(Rect2i(x, y, c, c)))
	return out


# --- clip --------------------------------------------------------------------------------

## Clip to a rounded rect; `radii` = [top-left, top-right, bottom-right, bottom-left].
func clip_rrect(r: Rect2, radii := [0.0, 0.0, 0.0, 0.0]) -> void:
	_clip.resize(w * h)
	_clip.fill(0.0)
	var t := _texel_rect(r, 1.0)
	for y in range(t.position.y, t.end.y):
		for x in range(t.position.x, t.end.x):
			_clip[y * w + x] = clampf(0.5 - _sd_rrect(_world(x, y), r, radii) * density, 0.0, 1.0)


func clip_poly(points: PackedVector2Array) -> void:
	_clip.resize(w * h)
	_clip.fill(0.0)
	var t := _texel_rect(_bounds(points), 1.0)
	for y in range(t.position.y, t.end.y):
		for x in range(t.position.x, t.end.x):
			_clip[y * w + x] = clampf(0.5 - _sd_poly(_world(x, y), points) * density, 0.0, 1.0)


func unclip() -> void:
	_clip = PackedFloat32Array()


# --- shapes ------------------------------------------------------------------------------

## Axis-aligned rect, exact area coverage (crisp on texel-aligned edges).
func rect(r: Rect2, fill, alpha := 1.0) -> void:
	var r2 := Rect2(r.position + origin, r.size)
	var x0 := r2.position.x * density
	var y0 := r2.position.y * density
	var x1 := r2.end.x * density
	var y1 := r2.end.y * density
	var t := _texel_rect(r, 0.0)
	for y in range(t.position.y, t.end.y):
		var cy := clampf(minf(y + 1.0, y1) - maxf(float(y), y0), 0.0, 1.0)
		if cy <= 0.0:
			continue
		for x in range(t.position.x, t.end.x):
			var cx := clampf(minf(x + 1.0, x1) - maxf(float(x), x0), 0.0, 1.0)
			if cx > 0.0:
				_put(x, y, _col(fill, x, y), cx * cy * alpha)


## Rounded rect; radius a float or [tl, tr, br, bl].
func rrect(r: Rect2, radius, fill, alpha := 1.0) -> void:
	var radii: Array = radius if radius is Array else [radius, radius, radius, radius]
	var t := _texel_rect(r, 1.0)
	for y in range(t.position.y, t.end.y):
		for x in range(t.position.x, t.end.x):
			var c := clampf(0.5 - _sd_rrect(_world(x, y), r, radii) * density, 0.0, 1.0)
			if c > 0.0:
				_put(x, y, _col(fill, x, y), c * alpha)


func circle(center: Vector2, radius: float, fill, alpha := 1.0) -> void:
	var t := _texel_rect(Rect2(center - Vector2(radius, radius), Vector2(radius, radius) * 2.0), 1.0)
	for y in range(t.position.y, t.end.y):
		for x in range(t.position.x, t.end.x):
			var c := clampf(0.5 - (_world(x, y).distance_to(center) - radius) * density, 0.0, 1.0)
			if c > 0.0:
				_put(x, y, _col(fill, x, y), c * alpha)


## Ring (circle outline) of `width` centred on `radius`.
func ring(center: Vector2, radius: float, width: float, fill, alpha := 1.0) -> void:
	var o := radius + width
	var t := _texel_rect(Rect2(center - Vector2(o, o), Vector2(o, o) * 2.0), 1.0)
	for y in range(t.position.y, t.end.y):
		for x in range(t.position.x, t.end.x):
			var d := absf(_world(x, y).distance_to(center) - radius) - width * 0.5
			var c := clampf(0.5 - d * density, 0.0, 1.0)
			if c > 0.0:
				_put(x, y, _col(fill, x, y), c * alpha)


## Filled polygon (any winding, convex or not).
func poly(points: PackedVector2Array, fill, alpha := 1.0) -> void:
	var t := _texel_rect(_bounds(points), 1.0)
	for y in range(t.position.y, t.end.y):
		for x in range(t.position.x, t.end.x):
			var c := clampf(0.5 - _sd_poly(_world(x, y), points) * density, 0.0, 1.0)
			if c > 0.0:
				_put(x, y, _col(fill, x, y), c * alpha)


## Round-capped segment of `width`.
func line(a: Vector2, b: Vector2, width: float, fill, alpha := 1.0) -> void:
	var hw := width * 0.5
	var t := _texel_rect(Rect2(a, Vector2.ZERO).expand(b).grow(hw), 1.0)
	for y in range(t.position.y, t.end.y):
		for x in range(t.position.x, t.end.x):
			var p := _world(x, y)
			var d := p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b)) - hw
			var c := clampf(0.5 - d * density, 0.0, 1.0)
			if c > 0.0:
				_put(x, y, _col(fill, x, y), c * alpha)


## Open polyline of round-capped segments (one pass per segment).
func polyline(points: PackedVector2Array, width: float, fill, alpha := 1.0) -> void:
	for i in points.size() - 1:
		line(points[i], points[i + 1], width, fill, alpha)


## Soft round glow: alpha falls off smoothly from `inner` to `outer` (world units).
## For baked halos only; on screen use HdDraw.glow (additive).
func glow(center: Vector2, inner: float, outer: float, col: Color, alpha := 1.0) -> void:
	var t := _texel_rect(Rect2(center - Vector2(outer, outer), Vector2(outer, outer) * 2.0), 1.0)
	for y in range(t.position.y, t.end.y):
		for x in range(t.position.x, t.end.x):
			var d := _world(x, y).distance_to(center)
			if d < outer:
				var k := 1.0 - smoothstep(inner, outer, d)
				_put(x, y, col, k * k * alpha)


## Outlined shapes: the ink shape grown by `ow`, then the fill (the house style).
func rect_o(r: Rect2, fill, ink: Color, ow: float, radius := 0.0) -> void:
	rrect(r.grow(ow), radius + ow if radius > 0.0 else 0.0, ink)
	if radius > 0.0:
		rrect(r, radius, fill)
	else:
		rect(r, fill)


func poly_o(points: PackedVector2Array, fill, ink: Color, ow: float) -> void:
	var grown := Geometry2D.offset_polygon(points, ow, Geometry2D.JOIN_ROUND)
	for g in grown:
		if not Geometry2D.is_polygon_clockwise(g) or grown.size() == 1:
			poly(g, ink)
	poly(points, fill)


func circle_o(center: Vector2, radius: float, fill, ink: Color, ow: float) -> void:
	circle(center, radius + ow, ink)
	circle(center, radius, fill)


# --- fills ---------------------------------------------------------------------------------

## Vertical gradient between world y0 and y1 (clamped beyond).
static func vgrad(top: Color, bottom: Color, y0: float, y1: float) -> Callable:
	return func(p: Vector2) -> Color: return top.lerp(bottom, clampf((p.y - y0) / maxf(y1 - y0, 0.001), 0.0, 1.0))


static func hgrad(left: Color, right: Color, x0: float, x1: float) -> Callable:
	return func(p: Vector2) -> Color: return left.lerp(right, clampf((p.x - x0) / maxf(x1 - x0, 0.001), 0.0, 1.0))


# --- internals -----------------------------------------------------------------------------

func _world(x: int, y: int) -> Vector2:
	return Vector2((x + 0.5) / density, (y + 0.5) / density) - origin


func _col(fill, x: int, y: int) -> Color:
	return fill if fill is Color else fill.call(_world(x, y))


func _texel_rect(r: Rect2, pad: float) -> Rect2i:
	var a := ((r.position + origin) * density - Vector2(pad, pad)).floor()
	var b := ((r.end + origin) * density + Vector2(pad, pad)).ceil()
	var x0 := clampi(int(a.x), 0, w)
	var y0 := clampi(int(a.y), 0, h)
	return Rect2i(x0, y0, clampi(int(b.x), 0, w) - x0, clampi(int(b.y), 0, h) - y0)


func _put(x: int, y: int, c: Color, cov: float) -> void:
	var i := y * w + x
	if not _clip.is_empty():
		cov *= _clip[i]
	var a := c.a * cov
	if a <= 0.0:
		return
	var k := 1.0 - a
	i *= 4
	_buf[i] = c.r * a + _buf[i] * k
	_buf[i + 1] = c.g * a + _buf[i + 1] * k
	_buf[i + 2] = c.b * a + _buf[i + 2] * k
	_buf[i + 3] = a + _buf[i + 3] * k


static func _bounds(points: PackedVector2Array) -> Rect2:
	var r := Rect2(points[0], Vector2.ZERO)
	for p in points:
		r = r.expand(p)
	return r


## Signed distance to a rounded rect (negative inside), world units.
static func _sd_rrect(p: Vector2, r: Rect2, radii: Array) -> float:
	var c := r.get_center()
	var half := r.size * 0.5
	var q := p - c
	var rad: float = radii[0] if q.x < 0.0 and q.y < 0.0 else (radii[1] if q.y < 0.0 else (radii[2] if q.x >= 0.0 else radii[3]))
	rad = minf(rad, minf(half.x, half.y))
	var d := q.abs() - half + Vector2(rad, rad)
	return d.max(Vector2.ZERO).length() + minf(maxf(d.x, d.y), 0.0) - rad


## Signed distance to a polygon (negative inside), world units.
static func _sd_poly(p: Vector2, pts: PackedVector2Array) -> float:
	var n := pts.size()
	var d := BIG
	var inside := false
	var j := n - 1
	for i in n:
		var a := pts[i]
		var b := pts[j]
		var e := b - a
		var t := clampf((p - a).dot(e) / maxf(e.length_squared(), 1.0e-9), 0.0, 1.0)
		d = minf(d, (p - a - e * t).length_squared())
		if (a.y > p.y) != (b.y > p.y) and p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x:
			inside = not inside
		j = i
	return -sqrt(d) if inside else sqrt(d)
