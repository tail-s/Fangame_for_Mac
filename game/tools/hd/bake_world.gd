extends SceneTree
## Bakes the HD WORLD textures (tools only, deterministic). Track T1a owns this driver;
## the painters are separate files found by discovery, so a track adds its art by
## ADDING files (docs/hd/OWNERS.md "File-name conventions"):
##   tools/hd/tilesets/<id>.gd   a tileset painter (extends tileset_painter.gd), baked
##                               to art/hd/tiles/<id>.png (16 x 6 cells, layout in
##                               tileset_painter.gd). The stage <id> is HD as soon as
##                               that PNG exists (HdPalette.is_hd).
##   tools/hd/bakes/<track>.gd   a track's other baked art: bake(only) returns
##                               {res path: Image}, saved here with Atlas.save.
##
##   godot --headless --path game -s res://tools/hd/bake_world.gd [-- <name> ...] [-- --only=tiles,spikes,catwalk]
##   godot --headless --path game --import        (always afterwards)
##
## <name>: a tileset id (training, trim, ...) or a bake module (t1a, t2, ...); none =
## everything. --only= (older form): "tiles" = every tileset, other words are passed to
## the bake modules (t2 answers to "spikes", t1a to "catwalk").

const Atlas = preload("res://tools/hd/atlas.gd")
const TilesetPainter = preload("res://tools/hd/tilesets/tileset_painter.gd")
const BAKES_DIR := "res://tools/hd/bakes/"


func _init() -> void:
	var only := ""
	var names: Array[String] = []
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = a.trim_prefix("--only=")
		elif not a.begins_with("--"):
			names.append(a)
	var t0 := Time.get_ticks_msec()
	var tilesets := TilesetPainter.discover()
	var ids := tilesets.keys()
	ids.sort()
	for id: String in ids:
		if names.is_empty() and (only == "" or "tiles" in only) or names.has(id):
			var painter = tilesets[id].new()
			painter.setup(id)
			Atlas.save(painter.bake(), painter.out_path())
	var mods := []
	for f in ResourceLoader.list_directory(BAKES_DIR):
		if f.ends_with(".gd"):
			mods.append(f.get_basename())
	mods.sort()
	for m: String in mods:
		var pass_only := only
		if not names.is_empty():
			if not names.has(m):
				continue
			pass_only = ""
		elif only != "" and only.replace("tiles", "").replace(",", "") == "":
			continue
		var out: Dictionary = load(BAKES_DIR + m + ".gd").new().bake(pass_only)
		for path: String in out:
			Atlas.save(out[path], path)
	print("bake_world: %d ms" % (Time.get_ticks_msec() - t0))
	quit()
