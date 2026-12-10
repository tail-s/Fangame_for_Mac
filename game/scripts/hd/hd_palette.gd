extends RefCounted
## HD WORLD stage palettes: the ONE place the nine tilesets (and the trim atlas) take
## their colours from, at bake time (tools/hd/bake_world.gd) and at run time (HdDraw
## for code-drawn stage parts: panes, voids, catwalks). Tracks restyle a stage here.
##
## Keys (all Color unless noted):
##   fill / dark / light     the structural material: base, shadow, lit tones (the base
##                           must stay darker than the characters' mid tones: walls are
##                           a backdrop for the action, the cap is what reads)
##   hi                      crisp highlight on lit edges
##   cap / cap_light / cap_dark   floor surface strip (the "you can stand here" colour)
##   accent                  status lights, glow inlays (drawn with HdStyle.GLOW_AMBIENT)
##                           never red / magenta (reserved for harm) and never in a
##                           reserved hue band (HdStyle.RESERVED; tests/hd_kit_test.gd)
##   back                    tint multiplied over the back wall (darker, bluer than fill)
##   void / void_edge        kill-zone body and its hazard lip (the glow that hangs DOWN
##                           from the opening; red is right here: the void kills)
##   glass                   pane tint (alpha = coverage)
##   pattern (String)        the material's interior pattern in bake_world.gd
##   cap_style (String)      floor surface: trim, glass, hazard, sand, snow, rubble, glow
## Only "training" and "trim" are baked at HD so far (HD_STAGES); every other entry is a
## starting point for track T1, from the 1x tilesets (tools/bake_tiles.gd) with caps and
## accents moved out of the reserved hue bands.
##
## OWNERSHIP: track T1 alone edits this file. Another track that needs per-stage colours
## of its own (device trims, enemy tints, backdrop skies) keeps them in its own file
## scripts/hd/palettes/<track>.gd (`const P := {"training": {...}, ...}`) and reads them
## with HdPalette.pick(P, theme); it may READ get_palette() here, never write it.

const HD_STAGES := ["training", "trim"]

const P := {
	"training": {"fill": "1f3b62", "dark": "142a47", "light": "2f5585", "hi": "6f9fd0",
			"cap": "7ff0a0", "cap_light": "dcffe6", "cap_dark": "2c8a5c", "accent": "5ee89a",
			"back": "0b1428", "void": "04050b", "void_edge": "ff3b4f", "glass": "8cc8ff",
			"pattern": "panel", "cap_style": "trim"},
	"trim": {"fill": "3a4458", "dark": "262d3c", "light": "56647e", "hi": "9aaccc",
			"cap": "9ad8b0", "cap_light": "e2f7ea", "cap_dark": "4a7a62", "accent": "5ee89a",
			"back": "141824", "void": "05060c", "void_edge": "8fd8ff", "glass": "8cc8ff",
			"pattern": "girder", "cap_style": "trim"},
	"prism_gecko": {"fill": "2b2452", "dark": "1d1838", "light": "40377a", "hi": "8c7ad8",
			"cap": "9d7ae6", "cap_light": "e2d4ff", "cap_dark": "5a3f9e", "accent": "e07af0",
			"back": "120e26", "void": "0c0a1c", "void_edge": "c8fbff", "glass": "b7a2ff",
			"pattern": "crystal", "cap_style": "glass"},
	"gravity_albatross": {"fill": "2f384c", "dark": "202737", "light": "47536c", "hi": "8ea0bf",
			"cap": "c8d0dc", "cap_light": "eef2f8", "cap_dark": "7c8798", "accent": "7ee08a",
			"back": "141a26", "void": "1b1230", "void_edge": "e2d4ff", "glass": "9fc0e0",
			"pattern": "hull", "cap_style": "hazard"},
	"solar_fennec": {"fill": "8a5a3c", "dark": "684230", "light": "ad7a52", "hi": "e0b083",
			"cap": "e0cfa6", "cap_light": "f7ead0", "cap_dark": "86785f", "accent": "b48cf0",
			"back": "3a2418", "void": "4a1408", "void_edge": "fff0b0", "glass": "ffd9a0",
			"pattern": "sandstone", "cap_style": "sand"},
	"cryo_narwhal": {"fill": "2f4b70", "dark": "22385a", "light": "4a6f98", "hi": "a8cde8",
			"cap": "9fc0dc", "cap_light": "e4f2fc", "cap_dark": "5f78a8", "accent": "8ea4ff",
			"back": "121e33", "void": "05060c", "void_edge": "8fd8ff", "glass": "c4e8ff",
			"pattern": "frost", "cap_style": "snow"},
	"terra_pangolin": {"fill": "4c3e35", "dark": "382d27", "light": "6a574b", "hi": "a88f7a",
			"cap": "927d66", "cap_light": "c7ae90", "cap_dark": "5c4c3e", "accent": "8fe07a",
			"back": "1e1814", "void": "12151d", "void_edge": "e34f5b", "glass": "9a8a78",
			"pattern": "rock", "cap_style": "rubble"},
	"pulse_cicada": {"fill": "283045", "dark": "1a2030", "light": "3d4760", "hi": "7c88a8",
			"cap": "b8f04a", "cap_light": "eaffc0", "cap_dark": "5e8a20", "accent": "8a9cff",
			"back": "10141f", "void": "141a28", "void_edge": "fff3a8", "glass": "a0e8e8",
			"pattern": "grate", "cap_style": "trim"},
	"final_eden_core": {"fill": "1c1634", "dark": "120e24", "light": "2c2350", "hi": "6a5aa8",
			"cap": "b08cff", "cap_light": "e6dcff", "cap_dark": "5a3fa0", "accent": "b78af3",
			"back": "0a0818", "void": "0c0a1c", "void_edge": "c8fbff", "glass": "c8b4ff",
			"pattern": "circuit", "cap_style": "glow"},
	"ice": {"fill": "5a8ab5", "dark": "466f99", "light": "86b2d8", "hi": "d4ecff",
			"cap": "9cbcd8", "cap_light": "e4f2fc", "cap_dark": "5f78a8", "accent": "98a8ff",
			"back": "1c2c44", "void": "05060c", "void_edge": "8fd8ff", "glass": "e0f4ff",
			"pattern": "ice", "cap_style": "snow"},
}


## Palette of a tileset theme with every colour parsed (unknown themes get training).
static func get_palette(theme: String) -> Dictionary:
	var src: Dictionary = P.get(theme, P.training)
	var out := {}
	for k in src:
		out[k] = src[k] if k in ["pattern", "cap_style"] else Color(src[k])
	return out


static func is_hd(theme: String) -> bool:
	return theme in HD_STAGES


## Per-stage colours from a track's own palette table (scripts/hd/palettes/*.gd):
## P[theme] (else P.training, else {}) with every "rrggbb" string parsed to a Color.
static func pick(table: Dictionary, theme: String) -> Dictionary:
	var src: Dictionary = table.get(theme, table.get("training", {}))
	var out := {}
	for k in src:
		var v = src[k]
		out[k] = Color(v) if v is String and Color.html_is_valid(v) else v
	return out
