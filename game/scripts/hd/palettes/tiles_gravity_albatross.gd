extends RefCounted
## Tile palette of the "gravity_albatross" tileset (track T1a; only that track edits this
## file). HdPalette discovers every scripts/hd/palettes/*.gd: the tiles_*.gd tables
## together are HdPalette.get_palette(theme), read by the tileset painter
## (tools/hd/tilesets/gravity_albatross.gd, once the track adds it) at bake
## time and by level_tiles_hd.gd at run time.
## Keys and rules: scripts/hd/hd_palette.gd (reserved hues, value bands; checked by
## tests/hd_kit_test.gd).

const P := {
	"gravity_albatross": {"fill": "2f384c", "dark": "202737", "light": "47536c", "hi": "8ea0bf",
		"cap": "c8d0dc", "cap_light": "eef2f8", "cap_dark": "7c8798", "accent": "7ee08a",
		"back": "141a26", "void": "1b1230", "void_edge": "e2d4ff", "glass": "9fc0e0",
		"pattern": "hull", "cap_style": "hazard"},
}
