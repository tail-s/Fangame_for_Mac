extends RefCounted
## Anti-aliased, density-aware CPU rasteriser for high-resolution sprite parts (tools
## only, not shipped). The successor of raster.gd for the part-drawn figures: the same
## kind of calls (poly / ellipse / limb / dot, 5-tone ramps, inner lines, finish() with
## a selective outline), but
##   - every coordinate and width is given in DESIGN units and multiplied by `unit`
##     (texels per design unit; the figures are designed on 2x canvases, so unit 3 is
##     6 texels per world unit),
##   - edges carry true alpha. Instead of brute-force supersampling, coverage is
##     computed from the exact signed distance of each texel centre to the shape (the
##     limit of supersampling for straight edges, and much faster in GDScript), so
##     silhouettes, tone bands, inner lines and the outline are all anti-aliased,
##   - bevel, inner-line and outline widths are design-unit lengths, so they keep
##     their weight at any density,
##   - shading stays cel: base tone, one shadow tone (far side + edges facing away),
##     one light band on edges facing the light and a crisp highlight on the most lit
##     ones. No gradients.
## Extra tools for hand-drawn detail: stroke() (panel lines, lids, mouths), "atop"
## shapes that only paint what is already drawn (cast shadows), a clip polygon, and
## smooth() to turn a few control points into a curved outline.
##
## Ramps are [line, shadow, base, light, highlight] like raster.gd.

const BIG := 1.0e9

## Texels per design unit.
var unit := 3.0
## Canvas size in texels.
var w := 0
var h := 0
## Result of finish().
var img: Image
## Direction *towards* the light (screen space, y down): from the upper front.
var light := Vector2(0.55, -0.85).normalized()
## Outer outline takes a deep shade of the colour it wraps (32-bit sprite style).
var selout := true
## Default widths in design units.
var outline_w := 0.75
var line_w := 0.5
var bevel_w := 1.25

var _px := PackedColorArray()        # straight colour + coverage per texel
var _dist := PackedFloat32Array()    # signed distance to the union of all shapes (texels)
var _ocol := PackedColorArray()      # base colour of the shape nearest to each texel
var _clip := PackedFloat32Array()    # clip coverage (empty = no clip)
var _clip_stack := []                # outer clips while a nested one is active
var _stroke_cov := {}                # texel index -> coverage of the stroke being drawn
var _bx0 := 1 << 30                  # bounding box of everything drawn (texels)
var _by0 := 1 << 30
var _bx1 := -1
var _by1 := -1


## A canvas of width x height design units at `texels_per_unit`.
func _init(width: float, height: float, texels_per_unit := 3.0) -> void:
	unit = texels_per_unit
	w = int(ceil(width * unit))
	h = int(ceil(height * unit))
	_px.resize(w * h)
	_px.fill(Color(0, 0, 0, 0))
	_dist.resize(w * h)
	_dist.fill(BIG)
	_ocol.resize(w * h)


## Fills a polygon (points in design units). opts:
##   shade (float, default 0.42): how far past the centre (towards the shadow side)
##     the interior turns to shadow; > 1 disables the interior shadow
##   flat (bool): single base tone, no bevel (glows, eyes, cast shadows)
##   line (bool, default true): dark inner line where this shape covers earlier ones
##   spec (bool, default true): highlight band on the most lit edges
##   bevel (float, design units): width of the light / shadow bands (default bevel_w)
##   light_w, shadow_w (float): the two band widths separately
##   line_w (float): inner line width (default line_w)
##   atop (bool): paint only where something is already drawn (never grows the shape)
##   alpha (float): opacity
##   outline (bool, default true; false inside a clip): counts for the outer
##     outline of finish()
func poly(points: PackedVector2Array, ramp: Array, opts := {}) -> void:
	var n0 := points.size()
	if n0 < 3:
		return
	var s := unit
	var flat: bool = opts.get("flat", false)
	var atop: bool = opts.get("atop", false)
	var opacity: float = opts.get("alpha", 1.0)
	var has_line: bool = opts.get("line", true) and not atop
	var spec: bool = opts.get("spec", true)
	var shade_cut: float = opts.get("shade", 0.42)
	var clipped := not _clip.is_empty()
	var track: bool = opts.get("outline", not clipped) and not atop
	var lw: float = float(opts.get("line_w", line_w)) * s
	var bw: float = float(opts.get("bevel", bevel_w)) * s
	var c_line: Color = ramp[0]
	var c_shadow: Color = ramp[1]
	var c_base: Color = ramp[2]
	var c_light: Color = ramp[3]
	var c_hi: Color = ramp[4]

	# Orientation, centre, bounds.
	var area := 0.0
	var c := Vector2.ZERO
	var minx := BIG
	var miny := BIG
	var maxx := -BIG
	var maxy := -BIG
	for i in n0:
		var a: Vector2 = points[i] * s
		var b: Vector2 = points[(i + 1) % n0] * s
		area += a.x * b.y - b.x * a.y
		c += a
		minx = minf(minx, a.x)
		miny = minf(miny, a.y)
		maxx = maxf(maxx, a.x)
		maxy = maxf(maxy, a.y)
	c /= n0
	var ccw := area > 0.0  # in y-down space a positive area means clockwise on screen
	var lx := light.x
	var ly := light.y
	var ext := 0.01
	for q in points:
		ext = maxf(ext, absf((q * s - c).dot(light)))

	# Edges (degenerate ones dropped), with outward normals and their light class.
	var ax := PackedFloat32Array()
	var ay := PackedFloat32Array()
	var ex := PackedFloat32Array()
	var ey := PackedFloat32Array()
	var il := PackedFloat32Array()
	var nx := PackedFloat32Array()
	var ny := PackedFloat32Array()
	var fl := PackedInt32Array()
	var per := 0.0
	for i in n0:
		var a: Vector2 = points[i] * s
		var e: Vector2 = points[(i + 1) % n0] * s - a
		var l2 := e.length_squared()
		if l2 < 1.0e-8:
			continue
		var len := sqrt(l2)
		per += len
		var en := e / len
		var nrm := Vector2(en.y, -en.x) if ccw else Vector2(-en.y, en.x)
		var lit := nrm.dot(light)
		var f := 0
		if lit > 0.35:
			f |= 1
		if lit < -0.3:
			f |= 2
		if lit > 0.8:
			f |= 4
		ax.append(a.x)
		ay.append(a.y)
		ex.append(e.x)
		ey.append(e.y)
		il.append(1.0 / l2)
		nx.append(nrm.x)
		ny.append(nrm.y)
		fl.append(f)
	var n := ax.size()
	if n < 3:
		return
	# Thin shapes get thinner bands (a strip keeps a base tone in the middle).
	var thick := absf(area) / maxf(per, 0.001)
	var cap := maxf(thick * 0.32, 0.9)
	var w_light := minf(float(opts.get("light_w", bw / s)) * s, cap)
	var w_shadow := minf(float(opts.get("shadow_w", bw / s)) * s, cap)
	var w_hi := w_light * 0.5
	var cut := -shade_cut * ext
	var hi_from := 0.55 * ext

	var m := 1.0
	if track:
		m = outline_w * s + 1.5
	var y0 := maxi(int(floor(miny - m)), 0)
	var y1 := mini(int(ceil(maxy + m)), h - 1)
	_grow(int(floor(minx - m)), y0, int(ceil(maxx + m)), y1)
	var shaded := not flat
	for y in range(y0, y1 + 1):
		var py := y + 0.5
		# Horizontal extent of the outline inside this row's band.
		var lo := py - m
		var hi := py + m
		var rx0 := BIG
		var rx1 := -BIG
		for i in n:
			var a_y := ay[i]
			var b_y := a_y + ey[i]
			if (a_y < lo and b_y < lo) or (a_y > hi and b_y > hi):
				continue
			var a_x := ax[i]
			var e_y := ey[i]
			var xa := a_x
			var xb := a_x + ex[i]
			if absf(e_y) > 1.0e-6:
				xa = a_x + clampf((lo - a_y) / e_y, 0.0, 1.0) * ex[i]
				xb = a_x + clampf((hi - a_y) / e_y, 0.0, 1.0) * ex[i]
			rx0 = minf(rx0, minf(xa, xb))
			rx1 = maxf(rx1, maxf(xa, xb))
		if rx0 > rx1:
			continue
		var xs := maxi(int(floor(rx0 - m)), 0)
		var xe := mini(int(ceil(rx1 + m)), w - 1)
		var row := y * w
		for x in range(xs, xe + 1):
			var px := x + 0.5
			var inside := false
			var best := BIG
			var bi := 0
			var bdx := 0.0
			var bdy := 0.0
			var dl := BIG
			var ds := BIG
			var dh := BIG
			for i in n:
				var a_y := ay[i]
				var e_x := ex[i]
				var e_y := ey[i]
				var rx := px - ax[i]
				var ry := py - a_y
				if (a_y > py) != (a_y + e_y > py):
					if rx < ry * e_x / e_y:
						inside = not inside
				var t := (rx * e_x + ry * e_y) * il[i]
				if t < 0.0:
					t = 0.0
				elif t > 1.0:
					t = 1.0
				var dx := rx - t * e_x
				var dy := ry - t * e_y
				var d2 := dx * dx + dy * dy
				if d2 < best:
					best = d2
					bi = i
					bdx = dx
					bdy = dy
				if shaded:
					var f := fl[i]
					if f != 0:
						if (f & 1) != 0 and d2 < dl:
							dl = d2
						if (f & 2) != 0 and d2 < ds:
							ds = d2
						if (f & 4) != 0 and d2 < dh:
							dh = d2
			var d := sqrt(best)
			var sd := -d if inside else d
			if sd >= m:
				continue
			var idx := row + x
			if track and (not clipped or _clip[idx] > 0.5):
				var dc := _dist[idx]
				if sd < dc + 0.6:
					_ocol[idx] = c_base
				if sd < dc:
					_dist[idx] = sd
			if sd >= 0.5:
				continue
			var cov := 0.5 - sd
			if cov > 1.0:
				cov = 1.0
			var col := c_base
			if shaded:
				var proj := (px - c.x) * lx + (py - c.y) * ly
				# Far side of the shape, and a band inside the edges facing away.
				var ws := cut - proj + 0.5
				if ds < BIG:
					var wb := w_shadow - sqrt(ds) + 0.5
					if wb > ws:
						ws = wb
				if ws > 0.0:
					col = col.lerp(c_shadow, minf(ws, 1.0))
				# Light band inside the edges facing the light.
				if dl < BIG:
					var wl := w_light - sqrt(dl) + 0.5
					if wl > 0.0:
						col = col.lerp(c_light, minf(wl, 1.0))
				# Crisp highlight on the most lit edges of the lit side.
				if spec and dh < BIG:
					var wh := minf(w_hi - sqrt(dh) + 0.5, proj - hi_from + 0.5)
					if wh > 0.0:
						col = col.lerp(c_hi, minf(wh, 1.0))
			if has_line and sd > -lw - 0.5:
				# Inner line: a band inside the edge, only where an earlier shape
				# lies just outside it (the silhouette gets the outer outline instead).
				var wline := cov - clampf(0.5 - (sd + lw), 0.0, 1.0)
				if wline > 0.0:
					var qx := int(floor(px - bdx + nx[bi] * 1.5))
					var qy := int(floor(py - bdy + ny[bi] * 1.5))
					if qx >= 0 and qy >= 0 and qx < w and qy < h:
						var under := _px[qy * w + qx].a
						if under > 0.0:
							col = col.lerp(c_line, wline / cov * under)
			var a_src := cov * opacity
			if clipped:
				a_src *= _clip[idx]
			if a_src <= 0.0:
				continue
			var dst := _px[idx]
			if atop:
				if dst.a > 0.0:
					var keep := dst.a
					dst = dst.lerp(col, a_src)
					dst.a = keep
					_px[idx] = dst
			elif dst.a >= 0.999 or a_src >= 0.999:
				var o := dst.lerp(col, a_src)
				o.a = 1.0
				_px[idx] = o
			else:
				var da := dst.a * (1.0 - a_src)
				var oa := a_src + da
				_px[idx] = Color((col.r * a_src + dst.r * da) / oa, (col.g * a_src + dst.g * da) / oa,
						(col.b * a_src + dst.b * da) / oa, oa)


## Extends the bounding box of everything drawn (texels).
func _grow(x0: int, y0: int, x1: int, y1: int) -> void:
	_bx0 = mini(_bx0, x0)
	_by0 = mini(_by0, y0)
	_bx1 = maxi(_bx1, x1)
	_by1 = maxi(_by1, y1)


## Ellipse (centre, radii, rotation in radians); the segment count follows its size.
func ellipse(center: Vector2, rx: float, ry: float, angle: float, ramp: Array, opts := {}) -> void:
	poly(ellipse_points(center, rx, ry, angle), ramp, opts)


## The outline ellipse() fills (design units).
func ellipse_points(center: Vector2, rx: float, ry: float, angle := 0.0) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var n := clampi(int(ceil(TAU * maxf(rx, ry) * unit / 3.0)), 12, 40)
	for i in n:
		var a := TAU * i / n
		pts.append(center + Vector2(cos(a) * rx, sin(a) * ry).rotated(angle))
	return pts


## Tapered segment from a (width wa) to b (width wb) with rounded ends (the caps reach
## 0.35 of the width past the end points, like raster.gd).
func limb(a: Vector2, b: Vector2, wa: float, wb: float, ramp: Array, opts := {}) -> void:
	var d := b - a
	if d.length() < 0.01:
		ellipse(a, wa * 0.5, wa * 0.5, 0.0, ramp, opts)
		return
	var dir := d.normalized()
	var n := Vector2(-dir.y, dir.x)
	var pts := PackedVector2Array()
	# Enough cap segments for the width in texels (about one per 3 texels of arc).
	var sb := clampi(int(ceil(PI * wb * 0.5 * unit / 3.0)), 4, 14)
	var sa := clampi(int(ceil(PI * wa * 0.5 * unit / 3.0)), 4, 14)
	for i in sb + 1:
		var t := -PI * 0.5 + PI * i / sb
		pts.append(b + dir * (wb * 0.35 * cos(t)) - n * (wb * 0.5 * sin(t)))
	for i in sa + 1:
		var t := -PI * 0.5 + PI * i / sa
		pts.append(a - dir * (wa * 0.35 * cos(t)) + n * (wa * 0.5 * sin(t)))
	poly(pts, ramp, opts)


## Flat disc of one colour (eye glints, gems, rivets); `radius` in design units.
func dot(p: Vector2, col: Color, radius := 0.5, opts := {}) -> void:
	var o := opts.duplicate()
	o["flat"] = true
	o["line"] = false
	ellipse(p, radius, radius, 0.0, [col, col, col, col, col], o)


## Flat polygon of one colour (no bevel, no inner line): cast shadows, eye parts.
func flat(points: PackedVector2Array, col: Color, opts := {}) -> void:
	var o := opts.duplicate()
	o["flat"] = true
	o["line"] = false
	poly(points, [col, col, col, col, col], o)


## Polyline of one colour with round joins and caps (panel lines, lids, mouths).
## `width` is a number or one width per point (design units). opts:
##   atop (bool, default true): paint only where something is already drawn; with
##     false the stroke is free-standing (it gets no outer outline)
##   alpha (float): opacity
func stroke(points: PackedVector2Array, width, col: Color, opts := {}) -> void:
	var n := points.size()
	if n < 2:
		return
	var s := unit
	var atop: bool = opts.get("atop", true)
	var opacity: float = opts.get("alpha", 1.0)
	var clipped := not _clip.is_empty()
	var hw := PackedFloat32Array()
	var wmax := 0.0
	for i in n:
		var wi: float = float(width[i]) if typeof(width) == TYPE_ARRAY else float(width)
		hw.append(wi * s * 0.5)
		wmax = maxf(wmax, wi * s * 0.5)
	var m := wmax + 1.0
	for i in n - 1:
		var a: Vector2 = points[i] * s
		var e: Vector2 = points[i + 1] * s - a
		var l2 := maxf(e.length_squared(), 1.0e-8)
		var x0 := maxi(int(floor(minf(a.x, a.x + e.x) - m)), 0)
		var x1 := mini(int(ceil(maxf(a.x, a.x + e.x) + m)), w - 1)
		var y0 := maxi(int(floor(minf(a.y, a.y + e.y) - m)), 0)
		var y1 := mini(int(ceil(maxf(a.y, a.y + e.y) + m)), h - 1)
		_grow(x0, y0, x1, y1)
		var h0 := hw[i]
		var h1 := hw[i + 1]
		for y in range(y0, y1 + 1):
			var py := y + 0.5
			for x in range(x0, x1 + 1):
				var px := x + 0.5
				var t := clampf(((px - a.x) * e.x + (py - a.y) * e.y) / l2, 0.0, 1.0)
				var dx := px - a.x - t * e.x
				var dy := py - a.y - t * e.y
				# Coverage of the band of half-width hh around the segment (a line
				# thinner than a texel covers only its own width).
				var hh := h0 + (h1 - h0) * t
				var dd := sqrt(dx * dx + dy * dy)
				var cov := minf(hh - dd + 0.5, 1.0) - maxf(0.5 - hh - dd, 0.0)
				if cov <= 0.0:
					continue
				var idx := y * w + x
				# Segments overlap at the joins: keep the strongest coverage per texel.
				var prev: float = _stroke_cov.get(idx, 0.0)
				if cov > prev:
					_stroke_cov[idx] = cov
	for idx in _stroke_cov:
		var a_src: float = _stroke_cov[idx] * opacity
		if clipped:
			a_src *= _clip[idx]
		if a_src <= 0.0:
			continue
		var dst := _px[idx]
		if atop:
			if dst.a > 0.0:
				var keep := dst.a
				dst = dst.lerp(col, a_src)
				dst.a = keep
				_px[idx] = dst
		else:
			var da := dst.a * (1.0 - a_src)
			var oa := a_src + da
			_px[idx] = Color((col.r * a_src + dst.r * da) / oa, (col.g * a_src + dst.g * da) / oa,
					(col.b * a_src + dst.b * da) / oa, oa)
	_stroke_cov.clear()


## Limits the following shapes to a polygon (design units) until unclip(). Clips nest:
## a clip inside a clip keeps the overlap of the two. A clipped shape counts for the
## outer outline only when it asks for it ("outline": true), and then only inside the
## clip, so hide the clip's own edge under another shape.
func clip(points: PackedVector2Array) -> void:
	var s := unit
	var n := points.size()
	var mask := PackedFloat32Array()
	mask.resize(w * h)
	mask.fill(0.0)
	var minx := BIG
	var miny := BIG
	var maxx := -BIG
	var maxy := -BIG
	var pts := PackedVector2Array()
	for q in points:
		pts.append(q * s)
		minx = minf(minx, q.x * s)
		miny = minf(miny, q.y * s)
		maxx = maxf(maxx, q.x * s)
		maxy = maxf(maxy, q.y * s)
	var x0 := maxi(int(floor(minx - 1.0)), 0)
	var x1 := mini(int(ceil(maxx + 1.0)), w - 1)
	var y0 := maxi(int(floor(miny - 1.0)), 0)
	var y1 := mini(int(ceil(maxy + 1.0)), h - 1)
	var outer := _clip
	var nested := not outer.is_empty()
	if n >= 3:
		for y in range(y0, y1 + 1):
			var py := y + 0.5
			for x in range(x0, x1 + 1):
				var idx := y * w + x
				if nested and outer[idx] <= 0.0:
					continue
				var px := x + 0.5
				var inside := false
				var best := BIG
				for i in n:
					var a: Vector2 = pts[i]
					var e: Vector2 = pts[(i + 1) % n] - a
					var rx := px - a.x
					var ry := py - a.y
					if (a.y > py) != (a.y + e.y > py):
						if rx < ry * e.x / e.y:
							inside = not inside
					var l2 := e.length_squared()
					var t := 0.0
					if l2 > 1.0e-8:
						t = clampf((rx * e.x + ry * e.y) / l2, 0.0, 1.0)
					var dx := rx - t * e.x
					var dy := ry - t * e.y
					best = minf(best, dx * dx + dy * dy)
				var sd := sqrt(best)
				if inside:
					sd = -sd
				var cv := clampf(0.5 - sd, 0.0, 1.0)
				if nested:
					cv *= outer[idx]
				mask[idx] = cv
	_clip_stack.append(outer)
	_clip = mask


## Ends the innermost clip.
func unclip() -> void:
	if _clip_stack.is_empty():
		_clip = PackedFloat32Array()
	else:
		_clip = _clip_stack.pop_back()


## Outer outline (anti-aliased, `outline_w` wide, under the shapes), then the image.
func finish(outline: Color) -> void:
	var ow := outline_w * unit
	var bytes := PackedByteArray()
	bytes.resize(w * h * 4)
	if _bx1 >= _bx0:
		for y in range(maxi(_by0, 0), mini(_by1, h - 1) + 1):
			var row := y * w
			for x in range(maxi(_bx0, 0), mini(_bx1, w - 1) + 1):
				var idx := row + x
				var c := _px[idx]
				var ao := clampf(ow - _dist[idx] + 0.5, 0.0, 1.0)
				if c.a <= 0.0 and ao <= 0.0:
					continue
				if ao > 0.0 and c.a < 0.999:
					var oc := outline
					if selout:
						# Selective outline: a deep shade of the colour it wraps.
						oc = _ocol[idx].darkened(0.68).lerp(outline, 0.45)
					var ua := ao * (1.0 - c.a)
					var oa := c.a + ua
					c = Color((c.r * c.a + oc.r * ua) / oa, (c.g * c.a + oc.g * ua) / oa,
							(c.b * c.a + oc.b * ua) / oa, oa)
				var o := idx * 4
				bytes[o] = int(clampf(c.r, 0.0, 1.0) * 255.0 + 0.5)
				bytes[o + 1] = int(clampf(c.g, 0.0, 1.0) * 255.0 + 0.5)
				bytes[o + 2] = int(clampf(c.b, 0.0, 1.0) * 255.0 + 0.5)
				bytes[o + 3] = int(clampf(c.a, 0.0, 1.0) * 255.0 + 0.5)
	img = Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, bytes)


## Curved outline through control points (Catmull-Rom; design units). A point given
## as Vector3(x, y, 1) or [x, y, 1] is a sharp corner. `closed` joins the last point
## to the first; `steps` points are produced per span.
static func smooth(points: Array, closed := true, steps := 5) -> PackedVector2Array:
	var p := PackedVector2Array()
	var corner := PackedByteArray()
	for q in points:
		if typeof(q) == TYPE_VECTOR2:
			p.append(q)
			corner.append(0)
		elif typeof(q) == TYPE_VECTOR3:
			p.append(Vector2(q.x, q.y))
			corner.append(1 if q.z > 0.5 else 0)
		else:
			p.append(Vector2(q[0], q[1]))
			corner.append(1 if (q as Array).size() > 2 and q[2] > 0.5 else 0)
	var n := p.size()
	var out := PackedVector2Array()
	if n < 2:
		return p
	var spans := n if closed else n - 1
	for i in spans:
		var i0 := (i - 1 + n) % n
		var i1 := i
		var i2 := (i + 1) % n
		var i3 := (i + 2) % n
		var a := p[i1]
		var b := p[i2]
		# Hermite tangents: central differences, one-sided at corners and open ends.
		var ta := (b - p[i0]) * 0.5
		var tb := (p[i3] - a) * 0.5
		if corner[i1] == 1 or (not closed and i1 == 0):
			ta = b - a
		if corner[i2] == 1 or (not closed and i2 == n - 1):
			tb = b - a
		if corner[i1] == 1 and corner[i2] == 1:
			out.append(a)
			continue
		for k in steps:
			var t := float(k) / steps
			var t2 := t * t
			var t3 := t2 * t
			out.append(a * (2.0 * t3 - 3.0 * t2 + 1.0) + ta * (t3 - 2.0 * t2 + t)
					+ b * (-2.0 * t3 + 3.0 * t2) + tb * (t3 - t2))
	if not closed:
		out.append(p[n - 1])
	return out


## 5-tone ramp from a base colour (hue-shifted: shadows cooler, lights warmer).
static func ramp_from(base: Color, line := Color("101b36")) -> Array:
	var shadow := base.darkened(0.32)
	shadow.h = wrapf(shadow.h + 0.03, 0.0, 1.0)
	var lit := base.lightened(0.28)
	var hi := base.lightened(0.62)
	var ln := base.darkened(0.5).lerp(line, 0.25)
	return [ln, shadow, base, lit, hi]
