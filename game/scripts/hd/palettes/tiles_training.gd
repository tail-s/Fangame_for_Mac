extends RefCounted
## Tile palette of the "training" tileset (track T1a; only that track edits this
## file). HdPalette discovers every scripts/hd/palettes/*.gd: the tiles_*.gd tables
## together are HdPalette.get_palette(theme), read by the tileset painter
## (tools/hd/tilesets/training.gd) at bake time and by level_tiles_hd.gd at run time.
## Keys and rules: scripts/hd/hd_palette.gd (reserved hues, value bands; checked by
## tests/hd_kit_test.gd).

const P := {
	"training": {"fill": "1f3b62", "dark": "142a47", "light": "2f5585", "hi": "6f9fd0",
		"cap": "7ff0a0", "cap_light": "dcffe6", "cap_dark": "2c8a5c", "accent": "5ee89a",
		"back": "0b1428", "void": "04050b", "void_edge": "ff3b4f", "glass": "8cc8ff",
		"pattern": "panel", "cap_style": "trim"},
}
