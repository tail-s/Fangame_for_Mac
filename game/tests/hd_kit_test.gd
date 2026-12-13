extends SceneTree
## HD WORLD kit tests (scripts/hd/, HD_WORLD.md): every stage palette keeps its
## saturated cap / accent / trim colours away from the reserved shot, pickup and harm
## hues, and HD stages keep the value bands; per-track palette tables obey the same rule;
## HD atlases have the documented size and are flagged as HD (HdTex.is_hd); the cached
## mesh path bakes once per key and replays; the begin/end pairing state stays clean.
## Run: godot --headless --path game -s res://tests/hd_kit_test.gd

const HdStyle = preload("res://scripts/hd/hd_style.gd")
const HdPalette = preload("res://scripts/hd/hd_palette.gd")
const HdTex = preload("res://scripts/hd/hd_tex.gd")
const HdDraw = preload("res://scripts/hd/hd_draw.gd")
const HdPrewarm = preload("res://scripts/hd/hd_prewarm.gd")
const TRACK_TABLES := ["devices_t2", "fx_t3", "enemies_t4", "bosses_t5", "ui_t6", "backdrops_t7"]
## Keys of a palette that are "signal" colours (saturated ones may not clash). "fill" is
## here too: shots fly across it, so a saturated fill may not sit in a reserved hue.
const SIGNAL_KEYS := ["cap", "cap_dark", "accent", "fill"]
## Key prefixes in track tables that are checked like signal colours: lights in the
## backdrop (windows, beacons) must not look like player tech or harm either.
const TRACK_SIGNAL_PREFIXES := ["signal", "window", "beacon", "cap", "accent", "trim"]
## Hairline highlights (under 1 unit wide): only their hue is checked, near-white is
## allowed (HD_WORLD.md §2.5).
const HAIRLINE_KEYS := ["cap_light"]

var _pass := 0
var _fail := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	test_reserved_hues()
	test_track_tables()
	test_value_bands()
	test_no_void_edge()
	test_backdrop_lights()
	test_atlases()
	test_new_shapes()
	test_eviction_and_prewarm()
	test_prewarm_sources()
	test_tex_retain()
	await test_cached_mesh()
	print("hd_kit_test: %d passed, %d failed" % [_pass, _fail])
	quit(1 if _fail > 0 else 0)


func _check(ok: bool, what: String) -> void:
	if ok:
		_pass += 1
	else:
		_fail += 1
		print("FAIL: ", what)


func test_reserved_hues() -> void:
	for theme in HdPalette.P:
		var pal := HdPalette.get_palette(theme)
		for k in SIGNAL_KEYS:
			var c: Color = pal[k]
			var r := HdStyle.reserved_clash(c)
			_check(r.ok, "%s.%s #%s clashes with reserved %s (gap %.0f deg)" % [theme, k, c.to_html(false), r.name, r.gap])
		for k in HAIRLINE_KEYS:
			var c: Color = pal[k]
			var r := HdStyle.reserved_clash(c)
			_check(r.ok or r.name == "white", "%s.%s #%s hue clashes with reserved %s" % [theme, k, c.to_html(false), r.name])
	# The reserved ramps themselves are far enough apart where they must differ.
	_check(HdStyle.reserved_clash(HdStyle.ENEMY[1]).name == "enemy", "enemy ramp is recognised as reserved")


func test_track_tables() -> void:
	for t in TRACK_TABLES:
		var scr: GDScript = load("res://scripts/hd/palettes/%s.gd" % t)
		_check(scr != null and scr.get_script_constant_map().has("P"), "palettes/%s.gd has a P table" % t)
		if scr == null:
			continue
		var table: Dictionary = scr.get_script_constant_map().get("P", {})
		for theme in table:
			var entry: Dictionary = table[theme]
			for k in entry:
				var v = entry[k]
				var is_sig: bool = k in SIGNAL_KEYS
				for pre in TRACK_SIGNAL_PREFIXES:
					is_sig = is_sig or String(k).begins_with(pre)
				if v is String and String(v).is_valid_html_color() and is_sig:
					var r := HdStyle.reserved_clash(Color(v))
					_check(r.ok, "%s[%s].%s clashes with reserved %s" % [t, theme, k, r.name])


## Bands for EVERY theme in the table (the starting data T1 restyles must be legal too).
func test_value_bands() -> void:
	for theme in HdPalette.P:
		var pal := HdPalette.get_palette(theme)
		var fill: float = (pal.fill as Color).get_luminance()
		var back: float = (pal.back as Color).get_luminance()
		var cap: float = (pal.cap as Color).get_luminance()
		_check(fill >= HdStyle.BAND_FILL.x and fill <= HdStyle.BAND_FILL.y, "%s fill luminance %.3f in band %s" % [theme, fill, HdStyle.BAND_FILL])
		_check(back <= HdStyle.BAND_BACKWALL_MAX, "%s back wall luminance %.3f <= %.2f" % [theme, back, HdStyle.BAND_BACKWALL_MAX])
		_check(fill - back >= HdStyle.FILL_OVER_BACK, "%s fill over back wall %.3f >= %.2f" % [theme, fill - back, HdStyle.FILL_OVER_BACK])
		_check(cap - fill >= HdStyle.CAP_OVER_FILL, "%s cap over fill %.3f >= %.2f" % [theme, cap - fill, HdStyle.CAP_OVER_FILL])


## The kill-zone lip is HOT on every stage: no palette carries its own lip colour.
func test_no_void_edge() -> void:
	for theme in HdPalette.P:
		_check(not (HdPalette.P[theme] as Dictionary).has("void_edge"), "%s has no void_edge key (the lip is always HOT)" % theme)


## Backdrop lights stay out of the reserved hues (cyan is player tech, amber the
## buster): the training towers' windows (backdrop.gd) and every theme's 2.5D prop
## light (depth_props.gd PRESETS). They are dim (alpha <= GLOW_AMBIENT), so near-white
## is allowed; the hue is what is checked.
func test_backdrop_lights() -> void:
	var Towers = load("res://scripts/level/backdrop.gd")
	var t = Towers.new()
	var r := HdStyle.reserved_clash(t.light)
	_check(r.ok or r.name == "white", "backdrop window light #%s clashes with reserved %s" % [t.light.to_html(false), r.name])
	t.free()
	var DepthProps = load("res://scripts/level/backdrops/depth_props.gd")
	for theme in DepthProps.PRESETS:
		var c := Color(DepthProps.PRESETS[theme].get("light", "ffffff"))
		var r2 := HdStyle.reserved_clash(c)
		_check(r2.ok or r2.name == "white", "depth_props[%s].light #%s clashes with reserved %s" % [theme, c.to_html(false), r2.name])


## radial / ring_grad / strip / haze build meshes (shapes the explosion and aura use).
func test_new_shapes() -> void:
	var m := HdDraw.bake_mesh(func() -> void:
		HdDraw.radial(null, Vector2.ZERO, 4.0, [[0.0, Color.WHITE], [0.5, Color.YELLOW], [1.0, Color(1, 0, 0, 0)]])
		HdDraw.ring_grad(null, Vector2.ZERO, 6.0, 2.0, Color.WHITE)
		HdDraw.strip(null, HdDraw.arc_pts(Vector2.ZERO, 5.0, 3.0, 0.0, TAU), 1.0, Color.WHITE, true)
		HdDraw.haze(null, HdDraw.ngon(Vector2.ZERO, 3.0), HdStyle.CYAN, 3.0))
	_check(m.get_surface_count() == 1 and m.surface_get_array_len(0) > 100, "new shapes bake into one mesh")


## LRU eviction keeps recently drawn meshes; prewarm bakes queued keys in budgeted steps.
func test_eviction_and_prewarm() -> void:
	var painter := func() -> void: HdDraw.disc(null, Vector2.ZERO, 1.0, Color.WHITE)
	var key := ["hd_kit_prewarm", randi()]
	HdDraw.prewarm([[key, painter]])
	_check(not HdDraw.is_cached(key), "prewarm only queues")
	var left := HdDraw.prewarm_step(100000)
	_check(left == 0 and HdDraw.is_cached(key), "prewarm_step bakes the queue")
	var before := HdDraw.cache_size()
	HdDraw._evict()
	_check(HdDraw.cache_size() == before - before / 4, "eviction drops a quarter (%d -> %d)" % [before, HdDraw.cache_size()])


## Every painter source gives unique [key, painter] pairs that bake, within budget.
func test_prewarm_sources() -> void:
	var all := HdPrewarm.entries_for(HdPrewarm.ENEMY_SOURCES)
	var keys := {}
	for e in all:
		keys[str(e[0])] = true
	_check(all.size() > 300 and keys.size() == all.size(), "prewarm entries unique (%d, %d keys)" % [all.size(), keys.size()])
	var t0 := Time.get_ticks_usec()
	var verts := 0
	for e in all:
		var m := HdDraw.bake_mesh(e[1])
		verts += m.surface_get_array_len(0) if m.get_surface_count() > 0 else 0
	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	print("hd_kit_test: prewarm %d meshes, %d vertices, %.0f ms" % [all.size(), verts, ms])
	# §7 budget: the whole stage set under 1.5 M vertices (about 34 MB); time is only
	# reported (other agents load this machine).
	_check(verts < 1500000, "prewarm vertex budget (%d)" % verts)
	_check(HdPrewarm.entries_for([]).size() < all.size(), "enemy painters only for enemies on the map")


## HdTex.retain drops tileset atlases not kept; get_tex reloads on demand.
func test_tex_retain() -> void:
	var a := HdTex.tileset("training")
	var b := HdTex.tileset("trim")
	_check(a != null and b != null, "both HD tilesets load")
	var n := HdTex.cache_size()
	HdTex.retain([a])
	_check(HdTex.cache_size() == n - 1, "retain drops the trim atlas (%d -> %d)" % [n, HdTex.cache_size()])
	_check(HdTex.tileset("training") == a, "the kept atlas is the same texture")
	_check(HdTex.tileset("trim") != null, "a dropped atlas loads again on demand")


func test_atlases() -> void:
	var stride := HdTex.CELL + 2 * HdTex.PAD
	for theme in HdPalette.HD_STAGES:
		var tex := HdTex.tileset(theme)
		_check(tex != null, "%s HD tileset loads" % theme)
		if tex == null:
			continue
		_check(HdTex.is_hd(tex), "%s HD tileset is flagged HD" % theme)
		_check(tex.get_width() == 16 * stride and tex.get_height() == 6 * stride,
				"%s atlas is 16 x 6 cells (%d x %d)" % [theme, tex.get_width(), tex.get_height()])
	for p in ["res://art/hd/devices/spikes.png", "res://art/hd/props/catwalk.png"]:
		var t := HdTex.get_tex(p)
		_check(t != null and HdTex.is_hd(t) and t.get_width() == stride, "%s is one HD cell" % p)
	var plain := CanvasTexture.new()
	_check(not HdTex.is_hd(plain), "a plain CanvasTexture is not HD")
	_check(not HdTex.is_hd(null), "null is not HD")


## The cached path: one bake per key, a replay costs no bake, a different key bakes.
func test_cached_mesh() -> void:
	var calls := [0]
	var painter := func() -> void:
		calls[0] += 1
		HdDraw.poly(null, HdDraw.ngon(Vector2.ZERO, 4.0), Color.WHITE)
	var node := Node2D.new()
	root.add_child(node)
	var key := ["hd_kit_test", randi()]
	node.draw.connect(func() -> void:
		HdDraw.cached(node, key, painter)
		HdDraw.cached(node, key, painter))
	node.queue_redraw()
	await process_frame
	await process_frame
	_check(calls[0] == 1, "a key bakes once (%d bakes for two draws)" % calls[0])
	var mesh := HdDraw.bake_mesh(painter)
	_check(mesh != null and mesh.get_surface_count() == 1, "bake_mesh gives one surface")
	node.queue_redraw()
	await process_frame
	_check(calls[0] == 2, "the next frame replays the cache (only the direct bake added)")
	node.queue_free()
