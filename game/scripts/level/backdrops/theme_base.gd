extends Node2D
## Base for one stage backdrop theme (see backdrop_set.gd): a fixed sky on a
## CanvasLayer behind everything, then Parallax2D layers from far to near.
##
## Coordinates are the DESIGN SCREEN: 384 x 216 units as seen when the camera's top
## edge is at REF_TOP (the usual view of a 20-row stage, camera at the bottom). Layers
## scroll only a little vertically, so taller stages shift them by a few units: draw
## every layer down to BOTTOM so no gap shows.
##
## The live view (Game.view_size()) can be taller or wider than the design screen
## (384 x 241 fullscreen on a MacBook Air). design_shift() says where the design
## screen sits inside it, and relayout() keeps everything there:
##   - in a stage (a camera scrolls the layers) the design screen sits at the BOTTOM
##     of the view: the stage floor and the horizons keep the relation the theme was
##     composed with, and a taller view shows more sky / ceiling above. Content that
##     must reach the top edge starts at y -40 or higher.
##   - without a camera (title, menus) it is centred, like the menus' design frame
##     (main.gd draws the world with Game.frame_offset() then).
## The sky gradient is stretched so its design rows stay on the design screen (its
## end colours continue beyond); sky extras (stars, glows) live in the sky's art node,
## which sits at design_shift(). Fill the parts of the view outside the design screen
## with sky_area() / cover(). Everything is laid out again when the view changes
## (window resized, fullscreen toggled) and when a stage camera comes or goes.
##
## Rules for readability: stay darker and lower in contrast than the stage tiles
## (fill #1c375b, cyan #00b8be top edges); no bright straight horizontal lines
## (they read as floors), no red, nothing that moves like an enemy or a shot.
## Each Painter fills a Batch once, so it costs ONE draw command per frame however
## many shapes it holds; animation only moves or fades nodes, or redraws a few
## tiny painters.

const Painter = preload("res://scripts/level/backdrops/painter.gd")
const Batch = preload("res://scripts/level/backdrops/batch.gd")
## Live view sizes (static functions; also usable from -s test scripts).
const GameView = preload("res://scripts/autoload/game.gd")
const Autoloads = preload("res://scripts/core/autoloads.gd")
const W := 384.0
const H := 216.0
const REF_TOP := 104.0
const BOTTOM := 300.0
## Rows of the sky gradient texture (drawn with linear filtering: no 7 px bands).
const SKY_ROWS := 512

## The BackdropSet that owns this theme (for flashes_enabled).
var root: Node
## Bright flashes started so far (lightning). Stays 0 while flashes are disabled.
var flash_count := 0
var _t := 0.0
## [CanvasItem, alpha lo, alpha hi, speed (rad/s), phase]
var _pulses: Array = []
var _layers: Array[Parallax2D] = []
var _sky_rect: TextureRect
var _sky_tex: GradientTexture2D
var _sky_stops: Array = []
var _sky_art: Node2D
## A stage camera was current at the last layout (see design_shift()).
var _camera_seen := false
## View and design shift of the last layout (painters redraw when they change).
var _laid_view := Vector2.ZERO
var _laid_shift := Vector2(-1, -1)


## Builds the sky and the layers as children. Overridden by each theme.
func build() -> void:
	pass


## Per-frame animation beyond the alpha pulses. Overridden by themes that need it.
func animate(_delta: float) -> void:
	pass


## Called after every layout (view or camera change) for theme-specific parts sized
## from the view. Overridden by themes that need it.
func view_laid_out() -> void:
	pass


func _ready() -> void:
	Autoloads.on_view_changed(relayout)
	relayout()


func _process(delta: float) -> void:
	if _has_camera() != _camera_seen:
		relayout()
	_t += delta
	for p in _pulses:
		p[0].modulate.a = lerpf(p[1], p[2], 0.5 + 0.5 * sin(_t * p[3] + p[4]))
	animate(delta)


func flashes_allowed() -> bool:
	return root == null or bool(root.get("flashes_enabled"))


## Hides any flash on screen now (flashes were just turned off). Overridden by
## themes that flash.
func stop_flashes() -> void:
	pass


# --- the live view -------------------------------------------------------------------

func _has_camera() -> bool:
	var vp := get_viewport()
	return vp != null and vp.get_camera_2d() != null


## Top-left of the design screen inside the live view (see the header): bottom-
## anchored in a stage, centred without a camera. Zero for a 384 x 216 view.
func design_shift() -> Vector2:
	if _camera_seen:
		return Vector2(0.0, GameView.view_extra().y)
	return GameView.frame_offset()


## The whole live view in design coordinates (sky art / design-screen space).
func cover() -> Rect2:
	return Rect2(-design_shift(), GameView.view_size())


## The sky from the top edge of the live view down to design y `bottom`, across the
## whole view width, in design coordinates (where a theme scatters its stars).
func sky_area(bottom: float) -> Rect2:
	var c := cover()
	return Rect2(c.position, Vector2(c.size.x, bottom - c.position.y))


## `count` scaled from a design-screen area to `area` (same density of stars).
static func scaled(count: int, area: Rect2, design: Rect2) -> int:
	return roundi(count * area.get_area() / maxf(design.get_area(), 1.0))


## Fits the sky, its art and the parallax layers to the live view (see the header).
## Runs on view changes, when a stage camera comes or goes, and once on entering.
func relayout() -> void:
	if not is_inside_tree():
		return
	_camera_seen = _has_camera()
	var view := GameView.view_size()
	var shift := design_shift()
	if _sky_rect != null:
		# One unit of margin: the stretch is fractional, the edges must not show.
		_sky_rect.position = Vector2(-1, -1)
		_sky_rect.size = view + Vector2(2, 2)
		_sky_tex.gradient = _sky_gradient((shift.y + 1.0) / (view.y + 2.0), H / (view.y + 2.0))
		_sky_art.position = shift
	for layer in _layers:
		var s := layer.scroll_scale
		if _camera_seen:
			# Parallax2D draws local y at screen y = y + scroll_offset.y - s.y * camera
			# top. This puts local y at design y (screen y - shift.y) while the camera's
			# bottom edge is at REF_TOP + H, as a 216-unit view's was; from there the
			# layer drifts by s.y of the camera's motion as before. (x is left alone:
			# autoscrolling layers keep their progress there.)
			layer.scroll_offset.y = s.y * REF_TOP + shift.y * (1.0 - s.y)
		else:
			# No camera: whatever the last one left behind goes; local == design (the
			# world itself is drawn with the centred frame offset).
			layer.screen_offset = Vector2.ZERO
			layer.scroll_offset.y = 0.0
	if not view.is_equal_approx(_laid_view) or not shift.is_equal_approx(_laid_shift):
		_laid_view = view
		_laid_shift = shift
		_redraw_painters(self)
	view_laid_out()


## The sky gradient with its design rows from view fraction `top`, `span` long; the
## end colours continue above and below.
func _sky_gradient(top: float, span: float) -> Gradient:
	var offsets := PackedFloat32Array()
	var colors := PackedColorArray()
	if top > 0.0:
		offsets.append(0.0)
		colors.append(_sky_stops[0][1])
	for s in _sky_stops:
		offsets.append(clampf(top + float(s[0]) * span, 0.0, 1.0))
		colors.append(s[1])
	if top + span < 1.0:
		offsets.append(1.0)
		colors.append(_sky_stops[-1][1])
	var gradient := Gradient.new()
	gradient.offsets = offsets
	gradient.colors = colors
	return gradient


func _redraw_painters(node: Node) -> void:
	if node is Painter:
		node.queue_redraw()
	for c in node.get_children():
		_redraw_painters(c)


# --- building blocks ----------------------------------------------------------------

## Fixed sky: vertical gradient [[offset, Color], ...] (offsets over the design
## screen's height) on CanvasLayer -10, covering the whole view. Returns the sky's art
## node: fixed extras (stars, glows, lightning) go there, in design coordinates.
func add_sky(stops: Array) -> Node2D:
	var layer := CanvasLayer.new()
	layer.name = "Sky"
	layer.layer = -10
	_sky_stops = stops
	_sky_tex = GradientTexture2D.new()
	_sky_tex.gradient = _sky_gradient(0.0, 1.0)
	_sky_tex.fill_to = Vector2(0, 1)
	_sky_tex.width = 1
	_sky_tex.height = SKY_ROWS
	_sky_rect = TextureRect.new()
	_sky_rect.texture = _sky_tex
	_sky_rect.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	# Any size (not at least the texture's SKY_ROWS), the gradient stretched over it.
	_sky_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_sky_rect.stretch_mode = TextureRect.STRETCH_SCALE
	_sky_rect.size = Vector2(W, H)
	_sky_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_sky_rect)
	_sky_art = Node2D.new()
	_sky_art.name = "Art"
	layer.add_child(_sky_art)
	add_child(layer)
	return _sky_art


## A Parallax2D layer. `scroll` is how much it follows the camera (far = small);
## `width` > 0 repeats it sideways every `width` units (content must tile there).
## The painter (if given) is its first child.
func add_layer(scroll: Vector2, width: float, paint := Callable()) -> Parallax2D:
	var layer := Parallax2D.new()
	layer.scroll_scale = scroll
	# Local y == design y when the camera top is at REF_TOP; relayout() keeps it so.
	layer.scroll_offset = Vector2(0, scroll.y * REF_TOP)
	_layers.append(layer)
	if width > 0.0:
		layer.repeat_size = Vector2(width, 0)
		layer.repeat_times = 3
	layer.z_index = -5
	add_child(layer)
	if paint.is_valid():
		painter(layer, paint)
	return layer


## Adds a Painter under `parent` that draws with `paint(batch)`.
func painter(parent: Node, paint: Callable) -> Node2D:
	var p := Painter.new()
	p.paint = paint
	parent.add_child(p)
	return p


## Fades `item` between two alphas forever (cheap: modulate only, no redraw).
func pulse(item: CanvasItem, lo: float, hi: float, speed: float, phase := 0.0) -> void:
	_pulses.append([item, lo, hi, speed, phase])
	item.modulate.a = lerpf(lo, hi, 0.5 + 0.5 * sin(phase))


# --- drawing helpers (static; they add shapes to a painter's Batch) ------------------

## Sum of sines that repeats every `period`: terms = [[cycles, amplitude, phase], ...].
static func wave(x: float, period: float, terms: Array) -> float:
	var y := 0.0
	for t in terms:
		y += float(t[1]) * sin(TAU * float(t[0]) * x / period + float(t[2]))
	return y


## Ground / rock mass under the periodic curve `base + wave(x)`, down to `bottom`,
## as `step` px columns (pixel steps; tiles seamlessly over `period`).
static func ridge(b: Batch, period: float, base: float, terms: Array, color: Color,
		bottom := BOTTOM, step := 2.0) -> void:
	var x := 0.0
	while x < period:
		var y := roundf(base + wave(x + step * 0.5, period, terms))
		b.rect(Rect2(x, y, step, bottom - y), color)
		x += step


## Rock hanging from `top` down to the periodic curve `base + wave(x)`.
static func overhang(b: Batch, period: float, base: float, terms: Array, color: Color,
		top := -80.0, step := 2.0) -> void:
	var x := 0.0
	while x < period:
		var y := roundf(base + wave(x + step * 0.5, period, terms))
		b.rect(Rect2(x, top, step, y - top), color)
		x += step


## Band of wavy thickness along a wavy line (rock strata).
static func band(b: Batch, period: float, top: float, top_terms: Array, thick: float,
		thick_terms: Array, color: Color, step := 4.0) -> void:
	var x := 0.0
	while x < period:
		var cx := x + step * 0.5
		var y := roundf(top + wave(cx, period, top_terms))
		var h := roundf(thick + wave(cx, period, thick_terms))
		if h > 0.0:
			b.rect(Rect2(x, y, step, h), color)
		x += step


## Hanging cable / power line from p to q with `sag` px of droop.
static func wire(b: Batch, p: Vector2, q: Vector2, sag: float, color: Color, width := 1.0) -> void:
	var pts := PackedVector2Array()
	for i in 17:
		var f := i / 16.0
		pts.append((p.lerp(q, f) + Vector2(0, sag * 4.0 * f * (1.0 - f))).round())
	b.polyline(pts, color, width)


## Lattice truss between two rails (x0, x1) from y_top down to y_bottom.
static func truss(b: Batch, x0: float, x1: float, y_top: float, y_bottom: float,
		color: Color, step := 8.0) -> void:
	b.rect(Rect2(x0, y_top, 1, y_bottom - y_top), color)
	b.rect(Rect2(x1, y_top, 1, y_bottom - y_top), color)
	var y := y_top
	var flip := false
	while y + step <= y_bottom:
		b.line(Vector2(x0 if flip else x1, y), Vector2(x1 if flip else x0, y + step), color)
		flip = not flip
		y += step


## Horizontal lattice boom from x0 to x1 (rails at y and y + depth).
static func boom(b: Batch, x0: float, x1: float, y: float, depth: float, color: Color,
		step := 8.0) -> void:
	b.rect(Rect2(x0, y, x1 - x0, 1), color)
	b.rect(Rect2(x0, y + depth, x1 - x0, 1), color)
	var x := x0
	var flip := false
	while x + step <= x1:
		b.line(Vector2(x, y if flip else y + depth), Vector2(x + step, y + depth if flip else y), color)
		flip = not flip
		x += step


## `count` 1 px stars inside `area`, alpha between lo and hi.
static func stars(b: Batch, rng: RandomNumberGenerator, count: int, area: Rect2,
		tint: Color, lo: float, hi: float) -> void:
	for i in count:
		var p := Vector2(roundf(rng.randf_range(area.position.x, area.end.x)),
				roundf(rng.randf_range(area.position.y, area.end.y)))
		b.rect(Rect2(p, Vector2.ONE), Color(tint, rng.randf_range(lo, hi)))


## Soft round glow: stacked translucent discs.
static func glow(b: Batch, center: Vector2, radius: float, color: Color, rings := 4) -> void:
	for i in rings:
		var f := 1.0 - float(i) / rings
		b.circle(center, radius * f, Color(color, color.a / rings), 24)
