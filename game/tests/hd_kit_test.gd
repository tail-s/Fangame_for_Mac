extends SceneTree
## HD WORLD kit tests (scripts/hd/, HD_WORLD.md): every stage palette keeps its
## saturated cap / accent / trim colours away from the reserved shot, pickup and harm
## hues, and HD stages keep the value bands; per-track palette tables obey the same rule;
## HD atlases have the documented size and are flagged as HD (HdTex.is_hd); the cached
## mesh path bakes once per key and replays; the begin/end pairing state stays clean.
## Everything is found by discovery (scripts/hd/palettes/*.gd, art/hd/tiles/*.png,
## art/hd/devices|props/*.png), so a track's new palette or atlas is checked without
## editing this file. Track T1a owns it; a track's own checks go in
## tests/hd_<track>_test.gd (template: tests/hd_template_test.gd).
## Run: godot --headless --path game -s res://tests/hd_kit_test.gd

const HdStyle = preload("res://scripts/hd/hd_style.gd")
const HdPalette = preload("res://scripts/hd/hd_palette.gd")
const HdTex = preload("res://scripts/hd/hd_tex.gd")
const HdDraw = preload("res://scripts/hd/hd_draw.gd")
const PALETTES := "res://scripts/hd/palettes/"
## Single-cell-grid HD art (one or more HD cells per image, HdTex.cell_src layout).
const CELL_ART := ["res://art/hd/devices/", "res://art/hd/props/"]
## Keys of a palette that are "signal" colours (saturated ones may not clash).
const SIGNAL_KEYS := ["cap", "cap_dark", "accent"]
## Hairline highlights (under 1 unit wide): only their hue is checked, near-white is
## allowed (HD_WORLD.md §2.5).
const HAIRLINE_KEYS := ["cap_light"]

var _pass := 0
var _fail := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	test_reserved_hues()
	test_discovery()
	test_track_tables()
	test_value_bands()
	test_atlases()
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
	for theme in HdPalette.themes():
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


## Palette files and baked tilesets are found, not listed: every palettes/*.gd has a P
## table, a tiles_<id>.gd defines exactly the palette of <id>, every baked tileset has a
## tile palette, and the two HD stages of the foundation stay HD.
func test_discovery() -> void:
	var tables := HdPalette.tables()
	for f in ResourceLoader.list_directory(PALETTES):
		if f.ends_with(".gd"):
			_check(tables.has(f.get_basename()), "palettes/%s has a const P table (discovered)" % f)
	for name: String in tables:
		if name.begins_with(HdPalette.TILES_PREFIX):
			var id := name.trim_prefix(HdPalette.TILES_PREFIX)
			_check(tables[name].keys() == [id], "palettes/%s.gd defines exactly P[\"%s\"]" % [name, id])
	for f in ResourceLoader.list_directory(HdPalette.TILES_ART):
		if f.ends_with(".png"):
			_check(HdPalette.themes().has(f.get_basename()), "baked tileset %s has a tile palette" % f)
	for theme in ["training", "trim"]:
		_check(HdPalette.hd_stages().has(theme), "%s is HD (art/hd/tiles/%s.png)" % [theme, theme])


func test_track_tables() -> void:
	var tables := HdPalette.tables()
	for t: String in tables:
		if t.begins_with(HdPalette.TILES_PREFIX):
			continue
		var table: Dictionary = tables[t]
		for theme in table:
			var entry: Dictionary = table[theme]
			for k in entry:
				var v = entry[k]
				if v is String and String(v).is_valid_html_color() and (k in SIGNAL_KEYS or String(k).begins_with("signal")):
					var r := HdStyle.reserved_clash(Color(v))
					_check(r.ok, "%s[%s].%s clashes with reserved %s" % [t, theme, k, r.name])


func test_value_bands() -> void:
	for theme in HdPalette.hd_stages():
		var pal := HdPalette.get_palette(theme)
		var fill: float = (pal.fill as Color).get_luminance()
		var back: float = (pal.back as Color).get_luminance()
		var cap: float = (pal.cap as Color).get_luminance()
		_check(fill >= HdStyle.BAND_FILL.x and fill <= HdStyle.BAND_FILL.y, "%s fill luminance %.3f in band %s" % [theme, fill, HdStyle.BAND_FILL])
		_check(back <= HdStyle.BAND_BACKWALL_MAX, "%s back wall luminance %.3f <= %.2f" % [theme, back, HdStyle.BAND_BACKWALL_MAX])
		_check(fill - back >= HdStyle.FILL_OVER_BACK, "%s fill over back wall %.3f >= %.2f" % [theme, fill - back, HdStyle.FILL_OVER_BACK])
		_check(cap - fill >= HdStyle.CAP_OVER_FILL, "%s cap over fill %.3f >= %.2f" % [theme, cap - fill, HdStyle.CAP_OVER_FILL])


func test_atlases() -> void:
	var stride := HdTex.CELL + 2 * HdTex.PAD
	for theme in HdPalette.hd_stages():
		var tex := HdTex.tileset(theme)
		_check(tex != null, "%s HD tileset loads" % theme)
		if tex == null:
			continue
		_check(HdTex.is_hd(tex), "%s HD tileset is flagged HD" % theme)
		_check(tex.get_width() == 16 * stride and tex.get_height() == 6 * stride,
				"%s atlas is 16 x 6 cells (%d x %d)" % [theme, tex.get_width(), tex.get_height()])
	for dir in CELL_ART:
		for f in ResourceLoader.list_directory(dir):
			if not f.ends_with(".png"):
				continue
			var t := HdTex.get_tex(dir + f)
			_check(t != null and HdTex.is_hd(t) and t.get_width() % stride == 0 and t.get_height() % stride == 0,
					"%s%s is a grid of HD cells" % [dir, f])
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
