extends RefCounted
## Tile palette of the "trim" tileset (track T1a; only that track edits this
## file). HdPalette discovers every scripts/hd/palettes/*.gd: the tiles_*.gd tables
## together are HdPalette.get_palette(theme), read by the tileset painter
## (tools/hd/tilesets/trim.gd) at bake time and by level_tiles_hd.gd at run time.
## Keys and rules: scripts/hd/hd_palette.gd (reserved hues, value bands; checked by
## tests/hd_kit_test.gd).

const P := {
	"trim": {"fill": "3a4458", "dark": "262d3c", "light": "56647e", "hi": "9aaccc",
		"cap": "9ad8b0", "cap_light": "e2f7ea", "cap_dark": "4a7a62", "accent": "5ee89a",
		"back": "141824", "void": "05060c", "void_edge": "8fd8ff", "glass": "8cc8ff",
		"pattern": "girder", "cap_style": "trim"},
}
