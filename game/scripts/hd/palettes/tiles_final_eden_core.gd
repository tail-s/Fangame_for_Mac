extends RefCounted
## Tile palette of the "final_eden_core" tileset (track T1c; only that track edits this
## file). HdPalette discovers every scripts/hd/palettes/*.gd: the tiles_*.gd tables
## together are HdPalette.get_palette(theme), read by the tileset painter
## (tools/hd/tilesets/final_eden_core.gd, once the track adds it) at bake
## time and by level_tiles_hd.gd at run time.
## Keys and rules: scripts/hd/hd_palette.gd (reserved hues, value bands; checked by
## tests/hd_kit_test.gd).

const P := {
	"final_eden_core": {"fill": "1c1634", "dark": "120e24", "light": "2c2350", "hi": "6a5aa8",
		"cap": "b08cff", "cap_light": "e6dcff", "cap_dark": "5a3fa0", "accent": "b78af3",
		"back": "0a0818", "void": "0c0a1c", "void_edge": "c8fbff", "glass": "c8b4ff",
		"pattern": "circuit", "cap_style": "glow"},
}
