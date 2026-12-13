extends RefCounted
## Tile palette of the "terra_pangolin" tileset (track T1c; only that track edits this
## file). HdPalette discovers every scripts/hd/palettes/*.gd: the tiles_*.gd tables
## together are HdPalette.get_palette(theme), read by the tileset painter
## (tools/hd/tilesets/terra_pangolin.gd, once the track adds it) at bake
## time and by level_tiles_hd.gd at run time.
## Keys and rules: scripts/hd/hd_palette.gd (reserved hues, value bands; checked by
## tests/hd_kit_test.gd).

const P := {
	"terra_pangolin": {"fill": "4c3e35", "dark": "382d27", "light": "6a574b", "hi": "a88f7a",
		"cap": "927d66", "cap_light": "c7ae90", "cap_dark": "5c4c3e", "accent": "8fe07a",
		"back": "1e1814", "void": "12151d", "void_edge": "e34f5b", "glass": "9a8a78",
		"pattern": "rock", "cap_style": "rubble"},
}
