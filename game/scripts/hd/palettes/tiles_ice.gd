extends RefCounted
## Tile palette of the "ice" tileset (track T1b; only that track edits this
## file). HdPalette discovers every scripts/hd/palettes/*.gd: the tiles_*.gd tables
## together are HdPalette.get_palette(theme), read by the tileset painter
## (tools/hd/tilesets/ice.gd, once the track adds it) at bake
## time and by level_tiles_hd.gd at run time.
## Keys and rules: scripts/hd/hd_palette.gd (reserved hues, value bands; checked by
## tests/hd_kit_test.gd).

const P := {
	"ice": {"fill": "5a8ab5", "dark": "466f99", "light": "86b2d8", "hi": "d4ecff",
		"cap": "9cbcd8", "cap_light": "e4f2fc", "cap_dark": "5f78a8", "accent": "98a8ff",
		"back": "1c2c44", "void": "05060c", "void_edge": "8fd8ff", "glass": "e0f4ff",
		"pattern": "ice", "cap_style": "snow"},
}
