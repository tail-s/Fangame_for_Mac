extends RefCounted
## The ONE place that knows what a map glyph means to the level validator
## (tools/validate_levels.gd). Today's glyphs (levels/README.md) and the new fixed
## glyphs of the level bible (refs/levels/BIBLE.md section 3, "Glyph registry") are
## both listed here; when the engine lands a glyph, only this table changes.
##
## A role is one of:
##   air       nothing (also fake 'f', mirrors, markers, pickups, enemies)
##   solid     collision for everyone, kickable, standable
##   cracked   'x': solid until a breaker opens its merged rectangle
##   gate      'g': solid; with `@def ... g group=` a switch gate (E6)
##   lethal    kills on contact (spikes, kill zone)
##   oneway    '-': standable from above, passable upward and downward (E5)
##   crumble   'c': standable, falls when stood on, solid from below and the side
##   holo      'o' / 'O': standable (either phase), kickable while solid
##   mover     'm' / 'n': swept cells standable (E4 amp/axis)
##   zone      '~' water, 'z' low gravity, '|' lift
##   switch    's': fires on body touch (E6)
## plus a `kind` tag the checks read (spawn, checkpoint, goal, enemy, capsule, tank,
## trigger, door, arena, emitter, electric, ice, mirror, fake).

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

## Glyphs the engine of today (phase 17) builds. Everything else in FIXED is a bible
## extension; the validator implements its semantics already (the engine is built in
## parallel) and the report names an extension glyph used before it exists.
const ENGINE_TODAY := ".#><vuiegx^fo/\\O~z|cmnPCGwt12345678+BbDdKY"

## Bible extension that brings each new glyph / header (for the report).
const EXTENSION := {
	"=": "E2", "W": "E2", "-": "E5", "A": "E7", "[": "E7", "]": "E7", "*": "E7",
	"s": "E6", "y": "E8", "r": "E8", "j": "E10",
}

## `@def <glyph> <base> key=value`: the bases E4 accepts and their keys.
const DEF_KEYS := {
	"m": ["axis", "amp", "period", "phase", "look"],
	"n": ["axis", "amp", "period", "phase", "look"],
	">": ["dir", "on", "off", "warn", "phase", "reach", "cut"],
	"<": ["dir", "on", "off", "warn", "phase", "reach", "cut"],
	"v": ["dir", "on", "off", "warn", "phase", "reach", "cut"],
	"u": ["dir", "on", "off", "warn", "phase", "reach", "cut"],
	"o": ["group", "phase"], "O": ["group", "phase"],
	"e": ["group", "phase", "cut"],
	"c": ["delay", "respawn"],
	"w": ["facing"], "t": ["facing"], "y": ["facing"], "r": ["facing"], "j": ["facing"],
	"s": ["group", "persist"],
	"g": ["group", "persist"],
	"+": ["id"],
}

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


static func is_extension(g: String) -> bool:
	return FIXED.has(g) and not ENGINE_TODAY.contains(g)
