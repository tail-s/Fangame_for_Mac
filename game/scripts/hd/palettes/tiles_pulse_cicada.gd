extends RefCounted
## Tile palette of the "pulse_cicada" tileset (track T1c; only that track edits this
## file). HdPalette discovers every scripts/hd/palettes/*.gd: the tiles_*.gd tables
## together are HdPalette.get_palette(theme), read by the tileset painter
## (tools/hd/tilesets/pulse_cicada.gd, once the track adds it) at bake
## time and by level_tiles_hd.gd at run time.
## Keys and rules: scripts/hd/hd_palette.gd (reserved hues, value bands; checked by
## tests/hd_kit_test.gd).

const P := {
	"pulse_cicada": {"fill": "283045", "dark": "1a2030", "light": "3d4760", "hi": "7c88a8",
		"cap": "b8f04a", "cap_light": "eaffc0", "cap_dark": "5e8a20", "accent": "8a9cff",
		"back": "10141f", "void": "141a28", "void_edge": "fff3a8", "glass": "a0e8e8",
		"pattern": "grate", "cap_style": "trim"},
}
