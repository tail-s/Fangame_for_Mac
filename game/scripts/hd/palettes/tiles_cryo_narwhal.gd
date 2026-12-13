extends RefCounted
## Tile palette of the "cryo_narwhal" tileset (track T1b; only that track edits this
## file). HdPalette discovers every scripts/hd/palettes/*.gd: the tiles_*.gd tables
## together are HdPalette.get_palette(theme), read by the tileset painter
## (tools/hd/tilesets/cryo_narwhal.gd, once the track adds it) at bake
## time and by level_tiles_hd.gd at run time.
## Keys and rules: scripts/hd/hd_palette.gd (reserved hues, value bands; checked by
## tests/hd_kit_test.gd).

const P := {
	"cryo_narwhal": {"fill": "2f4b70", "dark": "22385a", "light": "4a6f98", "hi": "a8cde8",
		"cap": "9fc0dc", "cap_light": "e4f2fc", "cap_dark": "5f78a8", "accent": "8ea4ff",
		"back": "121e33", "void": "05060c", "void_edge": "8fd8ff", "glass": "c4e8ff",
		"pattern": "frost", "cap_style": "snow"},
}
