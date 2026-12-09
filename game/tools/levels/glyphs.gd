extends RefCounted
## The ONE place that knows what a map glyph means to the level validator
## (tools/validate_levels.gd). It follows what the engine builds (levels/README.md,
## scripts/level/map_format.gd and level.gd): the glyph set, the `@def` keys and the
## overlay alphabets come from the engine's own tables or must equal them, and
## tests/level_validator_test.gd test_glyphs_match_engine compares the roles below with
## level.gd (solids, spikes, zones, enemies, beam stops), so the two cannot drift.
##
## A role is one of:
##   air       nothing (also fake 'f', mirrors, markers, pickups, enemies)
##   solid     collision for everyone, kickable, standable
##   cracked   'x': solid until a breaker opens its merged rectangle
##   gate      'g': plain 'g' is a sealed solid (an `@alt` target); any `@def` of 'g' is a
##             switch gate of its `group=` (group a when it names none, like level.gd, E6)
##   lethal    kills on contact (spikes, kill zone)
##   oneway    '-': standable from above, passable upward and downward (E5)
##   crumble   'c': standable, falls when stood on, solid from below and the side
##   holo      'o' / 'O': standable (either phase), kickable while solid
##   mover     'm' / 'n': swept cells standable (E4 amp/axis)
##   zone      '~' water, 'z' low gravity, '|' lift
##   switch    's': fires on body touch (E6)
## plus a `kind` tag the checks read (spawn, checkpoint, goal, enemy, capsule, tank,
## trigger, door, arena, emitter, electric, ice, mirror, fake).

const MapFormat = preload("res://scripts/level/map_format.gd")

## glyph -> [role, kind]
const FIXED := {
	".": ["air", ""],
	"#": ["solid", "rock"],
	"=": ["solid", "trim"],        # E2 second material
	"W": ["solid", "pane"],        # E2 pane (solid, translucent)
	">": ["solid", "emitter"], "<": ["solid", "emitter"], "v": ["solid", "emitter"], "u": ["solid", "emitter"],
	"i": ["solid", "ice"],
	"e": ["solid", "electric"],
	"g": ["gate", "gate"],
	"x": ["cracked", "cracked"],
	"^": ["lethal", "spikes"],
	"A": ["lethal", "ceiling_spikes"],   # E7
	"[": ["lethal", "wall_spikes"],      # E7, attached to the solid on its LEFT
	"]": ["lethal", "wall_spikes"],      # E7, attached to the solid on its RIGHT
	"*": ["lethal", "kill_zone"],        # E7
	"f": ["air", "fake"],
	"o": ["holo", "holo"], "O": ["holo", "holo"],
	"/": ["air", "mirror"], "\\": ["air", "mirror"],
	"~": ["zone", "water"], "z": ["zone", "lowg"], "|": ["zone", "lift"],
	"-": ["oneway", "oneway"],           # E5
	"c": ["crumble", "crumble"],
	"m": ["mover", "mover"], "n": ["mover", "mover"],
	"s": ["switch", "switch"],           # E6
	"P": ["air", "spawn"], "C": ["air", "checkpoint"], "G": ["air", "goal"],
	"w": ["air", "enemy"], "t": ["air", "enemy"],
	"y": ["air", "enemy"], "r": ["air", "enemy"], "j": ["air", "enemy"],   # E8 / E10
	"1": ["air", "capsule"], "2": ["air", "capsule"], "3": ["air", "capsule"], "4": ["air", "capsule"],
	"5": ["air", "capsule"], "6": ["air", "capsule"], "7": ["air", "capsule"], "8": ["air", "capsule"],
	"+": ["air", "tank"],
	"B": ["air", "trigger"], "b": ["air", "trigger"],
	"D": ["air", "door"], "d": ["air", "door"],
	"K": ["air", "arena"], "Y": ["air", "arena"],
}

## Fixed glyphs the engine reads but does not build as the bible specifies yet: glyph ->
## what it builds instead (levels/README.md "Tiles"). The terrain is the same, so the
## validator checks such a map as specified and the replay still runs it.
const STAND_INS := {"j": "E10 hopper is not built yet: the engine spawns a walker"}

## `@def <glyph> <base> key=value`: the bases and keys the engine accepts (E4 plus the
## engine's `period=` on holograms and `on=` / `off=` / `warn=` on electric floors).
const DEF_KEYS = MapFormat.DEF_KEYS

## Overlay line alphabets (separate namespaces, E2 / E3).
const COVER_GLYPHS := {".": "", "%": "stage", "&": "trim"}
const BACK_GLYPHS := {
	".": "auto", ",": "plain", ":": "panel", "_": "window", "T": "column", "L": "lamp",
	"=": "rail", "!": "cable", "S": "shelf",
}

## Capsule digit -> armor half (scripts/armor/armor_data.gd CAPSULE_CODES) and the armor
## a half completes (check 3 drops that armor from the adversary).
const CAPSULE_HALF := {
	"1": "brave_1", "2": "defense_1", "3": "brave_2", "4": "defense_2",
	"5": "boost_1", "6": "ranger_1", "7": "boost_2", "8": "ranger_2",
}

## Laser / flame emitters: glyph -> direction (E4 `dir=` overrides).
const EMITTER_DIR := {">": Vector2i(1, 0), "<": Vector2i(-1, 0), "v": Vector2i(0, 1), "u": Vector2i(0, -1)}
const DIR_NAMES := {"right": Vector2i(1, 0), "left": Vector2i(-1, 0), "down": Vector2i(0, 1), "up": Vector2i(0, -1)}


static func is_fixed(g: String) -> bool:
	return FIXED.has(g)


static func role(g: String) -> String:
	return FIXED[g][0] if FIXED.has(g) else "free"


static func kind(g: String) -> String:
	return FIXED[g][1] if FIXED.has(g) else ""


## Printable ASCII that is not fixed, not a digit, not a space and not ';'.
static func is_free(g: String) -> bool:
	if g.length() != 1:
		return false
	var c := g.unicode_at(0)
	if c < 33 or c > 126 or g == ";" or (c >= 48 and c <= 57):
		return false
	return not FIXED.has(g)


static func free_list() -> String:
	var out := ""
	for c in range(33, 127):
		var g := String.chr(c)
		if is_free(g):
			out += g
	return out

