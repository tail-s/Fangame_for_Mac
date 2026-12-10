extends RefCounted
## HD WORLD runtime drawing kit: anti-aliased shapes, outlines, glows, energy cores,
## streaks and trails for everything that moves or changes every frame (shots, effects,
## code-drawn enemies, HUD). Static functions taking the CanvasItem to draw on, in world
## units, so they work from any _draw(). The canvas is drawn at the window's own
## resolution (stretch canvas_items), so these come out at native resolution.
##
## Rules (HD_WORLD.md):
##   - solid things: HdDraw.poly_o / disc_o (ink OUTLINE around, flat tones inside);
##   - energy: HdDraw.core / streak / spark, plus a halo with HdDraw.glow on an additive
##     layer (HdDraw.glow_layer) so it brightens whatever is behind it;
##   - no per-frame Image or texture creation: the soft textures below are made once.
##
##   func _ready(): _halo = HdDraw.glow_layer(self, _draw_halo)
##   func _draw():  HdDraw.core(self, Vector2.ZERO, 3.0, HdStyle.CYAN)
##   func _draw_halo(ci): HdDraw.glow(ci, Vector2.ZERO, 9.0, HdStyle.CYAN[1], HdStyle.GLOW_SHOT)
##   (call _halo.queue_redraw() whenever you queue_redraw())

const HdStyle = preload("res://scripts/hd/hd_style.gd")

## Width (world units) of the feather that anti-aliases filled polygons: about one
## device pixel on the target.
const AA := 0.14

static var _soft: Texture2D
static var _add_mat: CanvasItemMaterial


## Radial falloff texture (white, alpha 1 at the centre to 0 at the rim, smooth);
## made once.
static func soft_tex() -> Texture2D:
	if _soft == null:
		var g := Gradient.new()
		g.offsets = PackedFloat32Array([0.0, 0.25, 0.6, 1.0])
		g.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0.55), Color(1, 1, 1, 0.14), Color(1, 1, 1, 0)])
		var t := GradientTexture2D.new()
		t.gradient = g
		t.fill = GradientTexture2D.FILL_RADIAL
		t.fill_from = Vector2(0.5, 0.5)
		t.fill_to = Vector2(1.0, 0.5)
		t.width = 128
		t.height = 128
		var ct := CanvasTexture.new()
		ct.diffuse_texture = t
		ct.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		_soft = ct
	return _soft


## Shared additive material (one instance: batching keeps halos in few draw calls).
static func additive() -> CanvasItemMaterial:
	if _add_mat == null:
		_add_mat = CanvasItemMaterial.new()
		_add_mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	return _add_mat


## Adds an additive child to `owner` whose _draw calls `painter(ci)`. It draws over the
## owner (behind = true: under it). Redraw it whenever the owner redraws.
static func glow_layer(owner: Node2D, painter: Callable, behind := false) -> Node2D:
	var layer := Node2D.new()
	layer.name = "Glow"
	layer.material = additive()
	layer.show_behind_parent = behind
	layer.draw.connect(func() -> void: painter.call(layer))
	owner.add_child(layer)
	return layer


## HD art for something that lives in the level's Actors CanvasGroup (enemies, bosses,
## their shots, drops). That group's shader (fx/pixel_shade.gdshader) inks and bevels
## flat vector drawing; HD art carries its own outline and shading, so it is drawn
## outside the group instead: on "ActorsHd", a plain Node2D right after the Actors
## group in the level (same depth: behind the player and the player's shots, as
## before), following its owner through a RemoteTransform2D (physics interpolation
## keeps working). Outside a level (tests, tools) the art is simply a child.
## The owner keeps its logic, collision and node path; in _draw it calls
## HdDraw.redraw_art(self, art) and draws nothing itself.
##   var _art: Node2D
##   func _draw(): if _art == null: _art = HdDraw.actor_art(self, _paint)
##                 HdDraw.redraw_art(self, _art)
static func actor_art(owner: Node2D, painter: Callable) -> Node2D:
	var art := Node2D.new()
	art.name = "HdArt"
	art.draw.connect(func() -> void: painter.call(art))
	var group := owner.get_parent()
	if not (group is CanvasGroup) or group.get_parent() == null:
		owner.add_child(art)
		return art
	var level := group.get_parent()
	var host: Node2D = level.get_node_or_null("ActorsHd")
	if host == null:
		host = Node2D.new()
		host.name = "ActorsHd"
		level.add_child(host)
	if host.get_index() != group.get_index() + 1:
		level.move_child(host, group.get_index() + 1)
	host.add_child(art)
	art.global_transform = owner.global_transform
	art.reset_physics_interpolation()
	var follow := RemoteTransform2D.new()
	follow.name = "HdArtFollow"
	owner.add_child(follow)
	follow.remote_path = follow.get_path_to(art)
	owner.tree_exiting.connect(art.queue_free)
	return art


## Redraw the owner's HD art and match its visibility.
static func redraw_art(owner: CanvasItem, art: Node2D) -> void:
	if art == null or not is_instance_valid(art):
		return
	art.visible = owner.is_visible_in_tree()
	art.modulate = owner.modulate
	art.queue_redraw()


# --- light ---------------------------------------------------------------------------------

## Soft round halo of `radius` (world units). On an additive layer it adds light; on a
## normal one it is a soft translucent disc.
static func glow(ci: CanvasItem, pos: Vector2, radius: float, col: Color, alpha := HdStyle.GLOW_SHOT) -> void:
	if radius <= 0.0 or alpha <= 0.0:
		return
	ci.draw_texture_rect(soft_tex(), Rect2(pos - Vector2(radius, radius), Vector2(radius, radius) * 2.0), false,
			Color(col, col.a * alpha))


## Elongated halo along a -> b (streaks, beams, muzzle flashes).
static func glow_line(ci: CanvasItem, a: Vector2, b: Vector2, radius: float, col: Color, alpha := HdStyle.GLOW_SHOT) -> void:
	var d := b - a
	var len := d.length()
	if len < 0.001:
		glow(ci, a, radius, col, alpha)
		return
	ci.draw_set_transform((a + b) * 0.5, d.angle())
	ci.draw_texture_rect(soft_tex(), Rect2(-len * 0.5 - radius, -radius, len + radius * 2.0, radius * 2.0), false,
			Color(col, col.a * alpha))
	ci.draw_set_transform(Vector2.ZERO)


# --- solid shapes --------------------------------------------------------------------------
# Every primitive builds one triangle array (fill + a feather ring that fades to alpha 0
# over AA) and submits it with one canvas command: no polyline/circle stacks, so a
# shape costs one draw command and its edge is anti-aliased without MSAA.

static var _mp := PackedVector2Array()
static var _mc := PackedColorArray()
static var _mi := PackedInt32Array()


static var _hold := false


## Batch: between begin() and end(ci) every HdDraw shape (not glows) goes into ONE
## triangle array, so a whole painter (a gauge, an enemy) is a single draw command.
## Shapes still paint in call order; do not mix in draw_* / glow calls on the same
## canvas item inside the pair (they would land before the batch).
static func begin() -> void:
	_hold = true


static func end(ci: CanvasItem) -> void:
	_hold = false
	_emit(ci)


## A plain filled rect (no feather: for axis-aligned edges inside a batch).
static func rect(ci: CanvasItem, r: Rect2, col: Color) -> void:
	_fill(PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]), col, 0.0)
	_emit(ci)


static func _emit(ci: CanvasItem) -> void:
	if _hold:
		return
	if not _mi.is_empty():
		RenderingServer.canvas_item_add_triangle_array(ci.get_canvas_item(), _mi, _mp, _mc)
	_mp = PackedVector2Array()
	_mc = PackedColorArray()
	_mi = PackedInt32Array()


## Appends a filled polygon with a feathered edge to the pending mesh.
static func _fill(pts: PackedVector2Array, col: Color, feather := AA) -> void:
	var n := pts.size()
	if n < 3 or col.a <= 0.0:
		return
	var area := 0.0
	for i in n:
		area += pts[i].cross(pts[(i + 1) % n])
	if absf(area) < 0.000001:
		return
	var s := 1.0 if area > 0.0 else -1.0
	var base := _mp.size()
	var clear := Color(col, 0.0)
	for i in n:
		_mp.append(pts[i])
		_mc.append(col)
	var tris := PackedInt32Array()
	if not _convex(pts, s):
		tris = Geometry2D.triangulate_polygon(pts)
	if tris.is_empty():
		for i in range(1, n - 1):
			_mi.append_array([base, base + i, base + i + 1])
	else:
		for t in tris:
			_mi.append(base + t)
	if feather <= 0.0:
		return
	var outer := _mp.size()
	for i in n:
		var p0 := pts[(i - 1 + n) % n]
		var p1 := pts[i]
		var p2 := pts[(i + 1) % n]
		var n0 := (p1 - p0).orthogonal().normalized() * -s
		var n1 := (p2 - p1).orthogonal().normalized() * -s
		var m := n0 + n1
		m = m.normalized() if m.length_squared() > 0.0001 else n1
		_mp.append(p1 + m * feather / maxf(m.dot(n1), 0.35))
		_mc.append(clear)
	for i in n:
		var j := (i + 1) % n
		_mi.append_array([base + i, base + j, outer + j, base + i, outer + j, outer + i])


static func _convex(pts: PackedVector2Array, s: float) -> bool:
	var n := pts.size()
	for i in n:
		var a := pts[(i + 1) % n] - pts[i]
		var b := pts[(i + 2) % n] - pts[(i + 1) % n]
		if a.cross(b) * s < -0.000001:
			return false
	return true


static func _circle_pts(pos: Vector2, r: float) -> PackedVector2Array:
	var segs := clampi(int(sqrt(r) * 8.0) + 8, 12, 48)
	var out := PackedVector2Array()
	out.resize(segs)
	for i in segs:
		out[i] = pos + Vector2.from_angle(i * TAU / segs) * r
	return out


static func _capsule_pts(a: Vector2, b: Vector2, r: float) -> PackedVector2Array:
	var d := b - a
	if d.length_squared() < 0.000001:
		return _circle_pts(a, r)
	var ang := d.angle()
	var steps := clampi(int(r * 3.0) + 4, 4, 24)
	var out := PackedVector2Array()
	for i in steps + 1:
		out.append(b + Vector2.from_angle(ang - PI * 0.5 + PI * i / steps) * r)
	for i in steps + 1:
		out.append(a + Vector2.from_angle(ang + PI * 0.5 + PI * i / steps) * r)
	return out


## Filled polygon with anti-aliased edges.
static func poly(ci: CanvasItem, pts: PackedVector2Array, col: Color) -> void:
	_fill(pts, col)
	_emit(ci)


## Polygon with an ink outline of `ow` (HdStyle.OUTLINE) outside its edge (round joins).
static func poly_o(ci: CanvasItem, pts: PackedVector2Array, fill: Color, ink := HdStyle.INK, ow := HdStyle.OUTLINE) -> void:
	if pts.size() < 3:
		return
	for o in Geometry2D.offset_polygon(pts, ow, Geometry2D.JOIN_ROUND):
		_fill(o, ink)
	_fill(pts, fill, AA * 0.6)
	_emit(ci)


static func disc(ci: CanvasItem, pos: Vector2, r: float, col: Color) -> void:
	if r > 0.0:
		_fill(_circle_pts(pos, r), col)
		_emit(ci)


static func disc_o(ci: CanvasItem, pos: Vector2, r: float, fill: Color, ink := HdStyle.INK, ow := HdStyle.OUTLINE) -> void:
	_fill(_circle_pts(pos, r + ow), ink)
	_fill(_circle_pts(pos, r), fill, AA * 0.6)
	_emit(ci)


## Circle outline of `width` centred on radius r, feathered on both sides.
static func ring(ci: CanvasItem, pos: Vector2, r: float, width: float, col: Color) -> void:
	if r <= 0.0 or width <= 0.0 or col.a <= 0.0:
		return
	var segs := clampi(int(r * 5.0) + 16, 16, 96)
	var radii := [r - width * 0.5 - AA, r - width * 0.5, r + width * 0.5, r + width * 0.5 + AA]
	var alphas := [0.0, col.a, col.a, 0.0]
	var base := _mp.size()
	for i in segs:
		var u := Vector2.from_angle(i * TAU / segs)
		for k in 4:
			_mp.append(pos + u * maxf(radii[k], 0.0))
			_mc.append(Color(col, alphas[k]))
	for i in segs:
		var a := base + i * 4
		var b := base + ((i + 1) % segs) * 4
		for k in 3:
			_mi.append_array([a + k, b + k, b + k + 1, a + k, b + k + 1, a + k + 1])
	_emit(ci)


## Anti-aliased line with round caps.
static func line(ci: CanvasItem, a: Vector2, b: Vector2, width: float, col: Color) -> void:
	_fill(_capsule_pts(a, b, width * 0.5), col)
	_emit(ci)


static func line_o(ci: CanvasItem, a: Vector2, b: Vector2, width: float, col: Color, ink := HdStyle.INK, ow := HdStyle.OUTLINE) -> void:
	_fill(_capsule_pts(a, b, width * 0.5 + ow), ink)
	_fill(_capsule_pts(a, b, width * 0.5), col, AA * 0.6)
	_emit(ci)


## Rounded rect (anti-aliased) built from a polygon.
static func rrect(ci: CanvasItem, r: Rect2, radius: float, col: Color) -> void:
	poly(ci, rrect_points(r, radius), col)


static func rrect_points(r: Rect2, radius: float, steps := 3) -> PackedVector2Array:
	var rad := minf(radius, minf(r.size.x, r.size.y) * 0.5)
	var out := PackedVector2Array()
	var corners := [r.position + Vector2(rad, rad), Vector2(r.end.x - rad, r.position.y + rad),
			r.end - Vector2(rad, rad), Vector2(r.position.x + rad, r.end.y - rad)]
	for c in 4:
		for s in steps + 1:
			var a := PI + c * PI * 0.5 + s * (PI * 0.5) / steps
			out.append(corners[c] + Vector2.from_angle(a) * rad)
	return out


# --- energy --------------------------------------------------------------------------------

## Energy core: a rim of ramp[1], a lit body of ramp[2] off-centre towards the light,
## and a white-hot heart (ramp = [deep, mid, light, core]). One draw command.
static func core(ci: CanvasItem, pos: Vector2, r: float, ramp: Array) -> void:
	_fill(_circle_pts(pos, r), ramp[1])
	_fill(_circle_pts(pos + HdStyle.LIGHT * r * 0.12, r * 0.72), ramp[2])
	_fill(_circle_pts(pos + HdStyle.LIGHT * r * 0.2, r * 0.42), ramp[3])
	_emit(ci)


## Tapered streak from `tail` (thin) to `head` (width w), coloured `col`, with a
## brighter centre line: sparks, speed lines, comet tails.
static func streak(ci: CanvasItem, tail: Vector2, head: Vector2, w: float, col: Color, centre := Color(0, 0, 0, 0)) -> void:
	var d := head - tail
	var len := d.length()
	if len < 0.01:
		return
	var n := Vector2(-d.y, d.x) / len * (w * 0.5)
	var u := d / len
	_fill(PackedVector2Array([tail, head - u * w * 0.3 + n, head + u * w * 0.5, head - u * w * 0.3 - n]), col)
	if centre.a > 0.0:
		_fill(_capsule_pts(tail.lerp(head, 0.35), head, maxf(w * 0.35, AA) * 0.5), centre)
	_emit(ci)


## Four-point star (a glint or an impact flash): arms of `r`, waist `w`.
static func star(ci: CanvasItem, pos: Vector2, r: float, w: float, col: Color, angle := 0.0) -> void:
	var pts := PackedVector2Array()
	for i in 8:
		var a := angle + i * PI * 0.25
		pts.append(pos + Vector2.from_angle(a) * (r if i % 2 == 0 else w))
	poly(ci, pts, col)


## Ribbon through `pts` (oldest first) whose half-width grows from 0 to `w` / 2 at the
## newest point; fades with `col` alpha. Trails behind moving shots and blades.
static func trail(ci: CanvasItem, pts: PackedVector2Array, w: float, col: Color) -> void:
	var n := pts.size()
	if n < 2:
		return
	var left := PackedVector2Array()
	var right := PackedVector2Array()
	for i in n:
		var a := pts[maxi(i - 1, 0)]
		var b := pts[mini(i + 1, n - 1)]
		var d := (b - a).normalized()
		var k := float(i) / float(n - 1)
		var off := Vector2(-d.y, d.x) * w * 0.5 * k
		left.append(pts[i] + off)
		right.append(pts[i] - off)
	right.reverse()
	left.append_array(right)
	poly(ci, left, col)
