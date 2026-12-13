extends RefCounted
## HD WORLD palettes: the ONE lookup the nine tilesets (and the trim and ice atlases)
## take their colours from, at bake time (tools/hd/tilesets/<id>.gd) and at run time
## (level_tiles_hd.gd for code-drawn stage parts: panes, voids, catwalks), plus every
## track's own colour table. The colours themselves live in scripts/hd/palettes/, one
## file per owner (docs/hd/OWNERS.md), all DISCOVERED here, never registered:
##   palettes/tiles_<id>.gd   `const P := {"<id>": {...keys below...}}`: the tile palette
##                            of tileset <id> (owned by that tileset's track)
##   palettes/<area>_<track>.gd   `const P := {theme: {...}}`: a track's own per-stage
##                            colours (devices_t2, fx_t3, enemies_t4, bosses_t4b, ...),
##                            read with pick(P, theme) or for_track(name, theme)
## A stage is HD when its baked tileset art/hd/tiles/<id>.png exists (is_hd): a track
## turns a tileset on by ADDING its painter, palette and atlas, no list to edit.
##
## Keys (all Color unless noted):
##   fill / dark / light     the structural material: base, shadow, lit tones (the base
##                           must stay darker than the characters' mid tones: walls are
##                           a backdrop for the action, the cap is what reads)
##   hi                      crisp highlight on lit edges
##   cap / cap_light / cap_dark   floor surface strip (the "you can stand here" colour)
##   accent                  status lights, glow inlays (drawn with HdStyle.GLOW_AMBIENT)
##                           never red / magenta (reserved for harm) and never in a
##                           reserved hue band (HdStyle.RESERVED; tests/hd_kit_test.gd)
##   back                    tint multiplied over the back wall (darker, bluer than fill)
##   void / void_edge        kill-zone body and its hazard lip (the glow that hangs DOWN
##                           from the opening; red is right here: the void kills)
##   glass                   pane tint (alpha = coverage)
##   pattern (String)        the material's interior pattern (tileset painter's choice)
##   cap_style (String)      floor surface: trim, glass, hazard, sand, snow, rubble, glow
## Only "training" and "trim" are baked at HD so far (hd_stages()); every other tile
## palette is a starting point for its track, from the 1x tilesets (tools/bake_tiles.gd)
## with caps and accents moved out of the reserved hue bands.
##
## OWNERSHIP: track T1a edits this file (backward-compatible additions only); each
## palette file is its owner's. Discovery uses ResourceLoader.list_directory, which also
## lists scripts in an exported build.

const DIR := "res://scripts/hd/palettes/"
const TILES_PREFIX := "tiles_"
const TILES_ART := "res://art/hd/tiles/"

## name (file name without .gd) -> its P table; filled on first use.
static var _tables := {}
## theme -> raw tile palette (strings), merged from every tiles_*.gd.
static var _tiles := {}
static var _found := false


static func _discover() -> void:
	if _found:
		return
	_found = true
	var files := Array(ResourceLoader.list_directory(DIR))
	files.sort()
	for f: String in files:
		if not f.ends_with(".gd"):
			continue
		var scr = load(DIR + f)
		if not (scr is GDScript):
			continue
		var consts: Dictionary = scr.get_script_constant_map()
		if not consts.has("P") or not (consts.P is Dictionary):
			continue
		var name := f.get_basename()
		_tables[name] = consts.P
		if name.begins_with(TILES_PREFIX):
			for theme in consts.P:
				_tiles[theme] = consts.P[theme]


## Every palette table found in DIR: name -> P (tiles_<id> and the tracks' tables).
static func tables() -> Dictionary:
	_discover()
	return _tables


## The P table of palettes/<name>.gd ({} when there is none, so lookups never fail).
static func table(name: String) -> Dictionary:
	_discover()
	return _tables.get(name, {})


## Themes that have a tile palette (sorted).
static func themes() -> Array:
	_discover()
	var out := _tiles.keys()
	out.sort()
	return out


## Palette of a tileset theme with every colour parsed (unknown themes get training).
static func get_palette(theme: String) -> Dictionary:
	_discover()
	var src: Dictionary = _tiles.get(theme, _tiles.get("training", {}))
	var out := {}
	for k in src:
		out[k] = src[k] if k in ["pattern", "cap_style"] else Color(src[k])
	return out


## True when the theme's HD tileset is baked (art/hd/tiles/<theme>.png exists).
static func is_hd(theme: String) -> bool:
	return theme != "" and ResourceLoader.exists(TILES_ART + theme + ".png")


## Themes with a tile palette whose HD tileset is baked (what HD_STAGES listed).
static func hd_stages() -> Array:
	return themes().filter(func(t: String) -> bool: return is_hd(t))


## Per-stage colours from a track's own palette table (scripts/hd/palettes/*.gd):
## P[theme] (else P.training, else {}) with every "rrggbb" string parsed to a Color.
static func pick(table: Dictionary, theme: String) -> Dictionary:
	var src: Dictionary = table.get(theme, table.get("training", {}))
	var out := {}
	for k in src:
		var v = src[k]
		out[k] = Color(v) if v is String and Color.html_is_valid(v) else v
	return out


## pick() on the table of palettes/<name>.gd by name (e.g. "bosses_t4b").
static func for_track(name: String, theme: String) -> Dictionary:
	return pick(table(name), theme)
