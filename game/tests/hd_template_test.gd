extends SceneTree
## TEMPLATE for a track's own HD test (docs/hd/OWNERS.md "Tests"). Copy it to
## tests/hd_<track>_test.gd (e.g. tests/hd_t4b_test.gd), rename the class comment, keep
## the harness (_run / _check / the summary line), replace the example checks with the
## track's own. Same structure as tests/hd_kit_test.gd: no scene, headless, prints
## "FAIL: ..." per failed check and "<name>: N passed, M failed", exit code 1 on any
## failure. A track never edits another track's test; this template itself is T1a's and
## runs as a test of its own (the example checks pass on the foundation).
## Run: godot --headless --path game -s res://tests/hd_template_test.gd

const HdStyle = preload("res://scripts/hd/hd_style.gd")
const HdPalette = preload("res://scripts/hd/hd_palette.gd")
const HdTex = preload("res://scripts/hd/hd_tex.gd")
const HdDraw = preload("res://scripts/hd/hd_draw.gd")
## The track's palette table (scripts/hd/palettes/<name>.gd) and HD art folder.
const TABLE := "devices_t2"
const ART_DIR := "res://art/hd/devices/"

var _pass := 0
var _fail := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	test_palette()
	test_art()
	await test_draws()
	print("hd_template_test: %d passed, %d failed" % [_pass, _fail])
	quit(1 if _fail > 0 else 0)


func _check(ok: bool, what: String) -> void:
	if ok:
		_pass += 1
	else:
		_fail += 1
		print("FAIL: ", what)


## The track's palette table is discovered and every signal colour clears the reserved
## hues (hd_kit_test checks this for all tables too; a track adds its own rules here).
func test_palette() -> void:
	_check(HdPalette.tables().has(TABLE), "palettes/%s.gd is discovered" % TABLE)
	for theme in HdPalette.table(TABLE):
		var pal := HdPalette.for_track(TABLE, theme)
		for k in pal:
			if pal[k] is Color and String(k).begins_with("signal"):
				_check(HdStyle.reserved_clash(pal[k]).ok, "%s[%s].%s clears the reserved hues" % [TABLE, theme, k])


## The track's baked art loads as HD (mipmapped CanvasTexture, HdTex.is_hd) and fits the
## atlas budget (docs/hd/OWNERS.md: at most 4096 px a side).
func test_art() -> void:
	for f in ResourceLoader.list_directory(ART_DIR):
		if not f.ends_with(".png"):
			continue
		var t := HdTex.get_tex(ART_DIR + f)
		_check(t != null and HdTex.is_hd(t), "%s%s loads as HD" % [ART_DIR, f])
		if t != null:
			_check(t.get_width() <= 4096 and t.get_height() <= 4096, "%s%s fits 4096 px" % [ART_DIR, f])


## A painter draws through the cached-mesh path without leaving begin/end state open
## (replace with the track's painters: call them on a Node2D for a frame).
func test_draws() -> void:
	var node := Node2D.new()
	root.add_child(node)
	var painter := func() -> void: HdDraw.poly(null, PackedVector2Array([Vector2(0, 0), Vector2(8, 0), Vector2(4, 6)]), HdStyle.INK)
	var mesh := HdDraw.bake_mesh(painter)
	_check(mesh != null and mesh.get_surface_count() == 1, "an example painter bakes one mesh surface")
	await process_frame
	node.queue_free()
	await process_frame
