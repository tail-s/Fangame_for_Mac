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
##   back                    tint multiplied over the back wall (darker, bluer than fill)
##   void / void_edge        kill-zone body and its hot surface line
##   glass                   pane tint (alpha = coverage)
##   pattern (String)        the material's interior pattern in bake_world.gd
##   cap_style (String)      floor surface: trim, glass, hazard, sand, snow, rubble, glow
## Only "training" and "trim" are baked at HD so far (HD_STAGES); every other entry is a
## starting point for track T1, copied from the 1x tilesets (tools/bake_tiles.gd).

const HD_STAGES := ["training", "trim"]

const P := {
	"training": {"fill": "1f3b62", "dark": "142a47", "light": "2f5585", "hi": "6f9fd0",
			"cap": "00b8be", "cap_light": "8af5f8", "cap_dark": "006a7a", "accent": "2fe0f0",
			"back": "0b1428", "void": "05060c", "void_edge": "8fd8ff", "glass": "8cc8ff",
			"pattern": "panel", "cap_style": "trim"},
	"trim": {"fill": "3a4458", "dark": "262d3c", "light": "56647e", "hi": "9aaccc",
			"cap": "c9a845", "cap_light": "f5dc7a", "cap_dark": "7a6224", "accent": "ff4d5e",
			"back": "141824", "void": "05060c", "void_edge": "8fd8ff", "glass": "8cc8ff",
			"pattern": "girder", "cap_style": "trim"},
	"prism_gecko": {"fill": "2b2452", "dark": "1d1838", "light": "40377a", "hi": "8c7ad8",
			"cap": "9d7ae6", "cap_light": "e2d4ff", "cap_dark": "5a3f9e", "accent": "3de0ee",
			"back": "120e26", "void": "0c0a1c", "void_edge": "c8fbff", "glass": "b7a2ff",
			"pattern": "crystal", "cap_style": "glass"},
	"gravity_albatross": {"fill": "2f384c", "dark": "202737", "light": "47536c", "hi": "8ea0bf",
			"cap": "f0b84a", "cap_light": "ffe3a0", "cap_dark": "8a6420", "accent": "e34f5b",
			"back": "141a26", "void": "1b1230", "void_edge": "e2d4ff", "glass": "9fc0e0",
			"pattern": "hull", "cap_style": "hazard"},
	"solar_fennec": {"fill": "8a5a3c", "dark": "684230", "light": "ad7a52", "hi": "e0b083",
			"cap": "deae6c", "cap_light": "f7da9c", "cap_dark": "9a6e3c", "accent": "f0b84a",
			"back": "3a2418", "void": "4a1408", "void_edge": "fff0b0", "glass": "ffd9a0",
			"pattern": "sandstone", "cap_style": "sand"},
	"cryo_narwhal": {"fill": "2f4b70", "dark": "22385a", "light": "4a6f98", "hi": "a8cde8",
			"cap": "cfe6f7", "cap_light": "ffffff", "cap_dark": "7fa6c8", "accent": "8fd8ff",
			"back": "121e33", "void": "05060c", "void_edge": "8fd8ff", "glass": "c4e8ff",
			"pattern": "frost", "cap_style": "snow"},
	"terra_pangolin": {"fill": "4c3e35", "dark": "382d27", "light": "6a574b", "hi": "a88f7a",
			"cap": "927d66", "cap_light": "c7ae90", "cap_dark": "5c4c3e", "accent": "f0b84a",
			"back": "1e1814", "void": "12151d", "void_edge": "e34f5b", "glass": "9a8a78",
			"pattern": "rock", "cap_style": "rubble"},
	"pulse_cicada": {"fill": "283045", "dark": "1a2030", "light": "3d4760", "hi": "7c88a8",
			"cap": "f0d24a", "cap_light": "fff3a8", "cap_dark": "8a7420", "accent": "71dedf",
			"back": "10141f", "void": "141a28", "void_edge": "fff3a8", "glass": "a0e8e8",
			"pattern": "grate", "cap_style": "trim"},
	"final_eden_core": {"fill": "1c1634", "dark": "120e24", "light": "2c2350", "hi": "6a5aa8",
			"cap": "3de0ee", "cap_light": "c8fbff", "cap_dark": "1a7a88", "accent": "b78af3",
			"back": "0a0818", "void": "0c0a1c", "void_edge": "c8fbff", "glass": "c8b4ff",
			"pattern": "circuit", "cap_style": "glow"},
	"ice": {"fill": "5a8ab5", "dark": "466f99", "light": "86b2d8", "hi": "d4ecff",
			"cap": "e6f5ff", "cap_light": "ffffff", "cap_dark": "9cc4e4", "accent": "d7edf3",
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
