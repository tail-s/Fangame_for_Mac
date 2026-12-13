extends RefCounted
## Tile palette of the "prism_gecko" tileset (track T1a; only that track edits this
## file). HdPalette discovers every scripts/hd/palettes/*.gd: the tiles_*.gd tables
## together are HdPalette.get_palette(theme), read by the tileset painter
## (tools/hd/tilesets/prism_gecko.gd, once the track adds it) at bake
## time and by level_tiles_hd.gd at run time.
## Keys and rules: scripts/hd/hd_palette.gd (reserved hues, value bands; checked by
## tests/hd_kit_test.gd).

const P := {
	"prism_gecko": {"fill": "2b2452", "dark": "1d1838", "light": "40377a", "hi": "8c7ad8",
		"cap": "9d7ae6", "cap_light": "e2d4ff", "cap_dark": "5a3f9e", "accent": "e07af0",
		"back": "120e26", "void": "0c0a1c", "void_edge": "c8fbff", "glass": "b7a2ff",
		"pattern": "crystal", "cap_style": "glass"},
}
