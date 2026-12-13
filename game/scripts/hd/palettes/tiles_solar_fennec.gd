extends RefCounted
## Tile palette of the "solar_fennec" tileset (track T1b; only that track edits this
## file). HdPalette discovers every scripts/hd/palettes/*.gd: the tiles_*.gd tables
## together are HdPalette.get_palette(theme), read by the tileset painter
## (tools/hd/tilesets/solar_fennec.gd, once the track adds it) at bake
## time and by level_tiles_hd.gd at run time.
## Keys and rules: scripts/hd/hd_palette.gd (reserved hues, value bands; checked by
## tests/hd_kit_test.gd).

const P := {
	"solar_fennec": {"fill": "8a5a3c", "dark": "684230", "light": "ad7a52", "hi": "e0b083",
		"cap": "e0cfa6", "cap_light": "f7ead0", "cap_dark": "86785f", "accent": "b48cf0",
		"back": "3a2418", "void": "4a1408", "void_edge": "fff0b0", "glass": "ffd9a0",
		"pattern": "sandstone", "cap_style": "sand"},
}
