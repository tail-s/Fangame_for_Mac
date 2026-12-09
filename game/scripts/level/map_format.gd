extends RefCounted
## The stage file format (levels/README.md): header lines, map rows, the overlay lines
## `;F|` (secret cover, E3) and `;B|` (back-wall props, E2b), glyph definitions
## (`; @def`, E4), the glyph registry and the lint (E1). level.gd builds a stage from
## parse(); tools/level_lint.gd prints the problems parse() and lint_level() find.
##
## Format 1 is every map written before the redesign: it keeps today's behaviour (scan
## order laser phases, the walkable strip above row 0, no automatic back wall) and its
## problems are only warnings, except redesign syntax in it (_lint_legacy). `; @format 2` opts a map into the strict rules: problems
## are errors, the roof is sealed flush with row 0, device phases are explicit and the
## back wall is drawn by default.

## Fixed glyphs of the main grid: one meaning in every file (capsule digits aside).
const FIXED := ".#^xfoO><vu/\\~z|iegcmnPCGwt+BDKbdY=W-A[]*syrj"
## Armor capsules (ArmorData.CAPSULE_CODES).
const CAPSULES := "12345678"
## Stages that may hold no digit at all (no capsule lives there).
const NO_DIGIT_STAGES := ["training", "final_eden_core"]
## Overlay alphabets: separate namespaces from the main grid.
const FRONT_GLYPHS := ".%&"
const BACK_GLYPHS := ".,:_TL=!S"
## Header keys that may repeat: collected into arrays named key + "s".
const REPEATABLE := ["alt", "change", "def", "route", "shortcut", "exam", "beam"]
## `; @def` keys per base glyph (E4, E6, F5).
const DEF_KEYS := {
	"m": ["axis", "amp", "period", "phase", "look"],
	"n": ["axis", "amp", "period", "phase", "look"],
	">": ["dir", "on", "off", "warn", "phase", "reach", "cut"],
	"<": ["dir", "on", "off", "warn", "phase", "reach", "cut"],
	"v": ["dir", "on", "off", "warn", "phase", "reach", "cut"],
	"u": ["dir", "on", "off", "warn", "phase", "reach", "cut"],
	"o": ["group", "phase", "period"],
	"O": ["group", "phase", "period"],
	"e": ["group", "phase", "on", "off", "warn", "cut"],
	"c": ["delay", "respawn"],
	"w": ["facing"], "t": ["facing"], "y": ["facing"], "r": ["facing"], "j": ["facing"],
	"s": ["group", "persist"],
	"g": ["group", "persist"],
	"+": ["id"],
}
const NUMBER_KEYS := ["amp", "period", "phase", "on", "off", "warn", "reach", "delay", "respawn"]
const ENUM_KEYS := {
	"axis": ["x", "y"], "look": ["ice"], "dir": ["up", "down", "left", "right"],
	"facing": ["left", "right"], "persist": ["0", "1"],
}
## Keys whose value names a switch group.
const GROUP_KEYS := ["group", "cut"]
## Devices that run on a clock: a format 2 map gives each of them a phase.
const CLOCKED := ["m", "n", ">", "<", "v", "u", "o", "O", "e"]
## Main-grid glyphs added by the redesign (E2, E5-E8): no format 1 map uses them.
const NEW_GLYPHS := "-A[]*sryj=W"
## Glyphs attached to a solid on one side (E7 spikes, E8 ceiling turret) and the
## side their support is on.
const ATTACHED := {"^": Vector2i.DOWN, "A": Vector2i.UP, "[": Vector2i.LEFT, "]": Vector2i.RIGHT,
		"r": Vector2i.UP}
const SIDE_NAMES := {Vector2i.DOWN: "below", Vector2i.UP: "above", Vector2i.LEFT: "on its left",
		Vector2i.RIGHT: "on its right"}
## Default `@sky_floor`: exterior (sky) cells only in rows 0..27 (E2).
const SKY_FLOOR := 27
## What a mover's sweep and its rider's space must not touch (E4 mover rule), besides
## other sweeps: solids, devices, lethal cells and enemy spawns.
const SWEEP_BLOCKERS := "#><vuiegx=WcoODd-^A[]*wtyrj"


## Every printable ASCII glyph a file may bind with `@def` or `@alt` (E1 registry).
static func free_glyphs() -> String:
	var out := ""
	for code in range(33, 127):
		var ch := char(code)
		if not FIXED.contains(ch) and not "0123456789;".contains(ch):
			out += ch
	return out


static func is_free(ch: String) -> bool:
	return ch.length() == 1 and free_glyphs().contains(ch)


## `; @key value` header lines. Keys in REPEATABLE are collected into arrays (`alts`,
## `defs`, ...); every other key keeps its last value.
static func parse_meta(text: String) -> Dictionary:
	var out := {}
	for key in REPEATABLE:
		out[key + "s"] = []
	for raw in text.split("\n"):
		var line := raw.strip_edges()
		if line.begins_with("; @"):
			var body := line.substr(3)
			var space := body.find(" ")
			if space > 0:
				var key := body.substr(0, space)
				var value := body.substr(space + 1).strip_edges()
				if key in REPEATABLE:
					out[key + "s"].append(value)
				else:
					out[key] = value
	return out


## Parses a stage file. `condition` decides `@alt` lines (unset: every requirement
## unmet). Returns:
##   meta      header (parse_meta)
##   format    1 or 2
##   raw       map rows as written
##   src       rows after `@alt` (defined glyphs still in place)
##   rows      rows after `@def` (base glyphs): what level.gd builds
##   width     longest row
##   defs      glyph -> {"base": String, "params": Dictionary}
##   front     row -> its `;F|` line; back: row -> its `;B|` line
##   problems  [{"error": bool, "text": String}] (format 1: never errors)
static func parse(text: String, condition := Callable()) -> Dictionary:
	var out := {"meta": parse_meta(text), "front": {}, "back": {}, "problems": []}
	var meta: Dictionary = out.meta
	var fmt := str(meta.get("format", "1"))
	out.format = int(fmt) if fmt.is_valid_int() else 1
	var strict: bool = out.format >= 2
	var problems: Array = out.problems
	var rows := PackedStringArray()
	var row_lines: Array = []
	var after_row := false
	var lines := text.split("\n")
	for n in lines.size():
		var line := lines[n].trim_suffix("\r")
		if line.begins_with(";F|") or line.begins_with(";B|"):
			var kind := "front" if line[1] == "F" else "back"
			if not after_row:
				_add(problems, strict, "line %d: %s line is not directly under a map row" % [n + 1, line.left(3)])
			elif out[kind].has(rows.size() - 1):
				_add(problems, strict, "line %d: second %s line under map row %d" % [n + 1, line.left(3), rows.size() - 1])
			else:
				out[kind][rows.size() - 1] = line.substr(3)
			continue
		if line.begins_with(";"):
			after_row = false
			continue
		if line.strip_edges().begins_with(";"):
			_add(problems, strict, "line %d: header line not at column 0 (it also becomes map row %d)" % [n + 1, rows.size()])
		elif line != line.strip_edges(false, true) and not line.strip_edges().is_empty():
			_add(problems, strict, "line %d: trailing whitespace on map row %d" % [n + 1, rows.size()])
		rows.append(line)
		row_lines.append(n + 1)
		after_row = true
	while rows.size() > 0 and rows[rows.size() - 1].strip_edges().is_empty():
		rows.remove_at(rows.size() - 1)
	var width := 0
	for r in rows:
		width = maxi(width, r.length())
	for i in rows.size():
		if rows[i].strip_edges().is_empty():
			_add(problems, strict, "line %d: map row %d is blank" % [row_lines[i], i])
		elif rows[i].length() != width:
			_add(problems, strict, "line %d: map row %d is %d wide, the map is %d (ragged)" % [row_lines[i], i,
					rows[i].length(), width])
	out.raw = rows.duplicate()
	out.width = width
	var stage: String = meta.get("id", "")
	var alts := _read_alts(meta.get("alts", []), problems, strict)
	out.defs = _read_defs(meta.get("defs", []), problems, strict, stage)
	var placeholders := {}
	for a in alts:
		if out.defs.has(a.glyph):
			_add(problems, strict, "glyph '%s' is both an @alt placeholder and a @def glyph" % a.glyph)
		elif placeholders.has(a.glyph):
			_add(problems, strict, "@alt placeholder '%s' is bound twice" % a.glyph)
		placeholders[a.glyph] = true
	_check_glyphs(rows, alts, out.defs, stage, problems, strict)
	# @alt in file order (each line works on the result of the ones before), then @def.
	var src := rows.duplicate()
	for a in alts:
		var met: bool = condition.is_valid() and condition.call(a.req)
		var to: String = a.after if met else a.before
		for i in src.size():
			src[i] = src[i].replace(a.glyph, to)
	out.src = src
	var resolved := src.duplicate()
	for g in out.defs:
		for i in resolved.size():
			resolved[i] = resolved[i].replace(g, out.defs[g].base)
	out.rows = resolved
	for kind in ["front", "back"]:
		var alphabet := FRONT_GLYPHS if kind == "front" else BACK_GLYPHS
		var tag := ";F|" if kind == "front" else ";B|"
		for r in out[kind]:
			var ov: String = out[kind][r]
			if ov.length() > width:
				_add(problems, strict, "%s line under map row %d is %d wide, the map is %d" % [tag, r, ov.length(), width])
			for x in ov.length():
				if not alphabet.contains(ov[x]):
					_add(problems, strict, "%s line under map row %d: unknown glyph '%s' at column %d" % [tag, r,
							ov[x].c_escape(), x])
					break
	return out


## Save id of the HP tank at (x, y) (F5): `id=` of its `@def`, else keyed by its tile.
static func tank_id(stage: String, params: Dictionary, x: int, y: int) -> String:
	return params.get("id", "%s_hp_%d_%d" % [stage, x, y])


## What the save needs to know of a stage file (F5, game.gd): {"id": stage id,
## "format": 1 or 2, "tanks": {tank id: true}} with every HP tank either layout of its
## `@alt` lines places (every requirement unmet, every one met).
static func tank_info(text: String) -> Dictionary:
	var out := {"id": "", "format": 1, "tanks": {}}
	for met in [false, true]:
		var parsed := parse(text, func(_req: String) -> bool: return met)
		out.id = parsed.meta.get("id", "")
		out.format = parsed.format
		for y in parsed.rows.size():
			var row: String = parsed.rows[y]
			for x in row.length():
				if row[x] == "+":
					var g: String = parsed.src[y][x]
					var params: Dictionary = parsed.defs[g].params if parsed.defs.has(g) else {}
					out.tanks[tank_id(out.id, params, x, y)] = true
	return out


## Problems of a format 2 file are errors; those of a format 1 file only warnings.
static func _add(problems: Array, strict: bool, text: String) -> void:
	problems.append({"error": strict, "text": text})


## `; @alt <glyph> <requirement> <before> <after>` lines, in file order.
static func _read_alts(lines: Array, problems: Array, strict: bool) -> Array:
	var out := []
	for line in lines:
		var bits: PackedStringArray = line.split(" ", false)
		if bits.size() < 4 or bits[0].length() != 1:
			_add(problems, strict, "malformed @alt '%s' (wants <glyph> <requirement> <before> <after>)" % line)
			continue
		if not is_free(bits[0]):
			_add(problems, strict, "@alt placeholder '%s' is not a free glyph" % bits[0])
		for v in [bits[2], bits[3]]:
			if v.length() != 1:
				_add(problems, strict, "@alt '%s': '%s' is not one glyph (it would shift the row)" % [line, v])
		out.append({"glyph": bits[0], "req": bits[1], "before": bits[2], "after": bits[3]})
	return out


## `; @def <glyph> <base> key=value ...` lines: glyph -> {"base", "params"}.
static func _read_defs(lines: Array, problems: Array, strict: bool, stage: String) -> Dictionary:
	var out := {}
	for line in lines:
		var bits: PackedStringArray = line.split(" ", false)
		if bits.size() < 2 or bits[0].length() != 1 or bits[1].length() != 1:
			_add(problems, strict, "malformed @def '%s' (wants <glyph> <base> key=value ...)" % line)
			continue
		var g := bits[0]
		var base := bits[1]
		if not is_free(g):
			_add(problems, strict, "@def glyph '%s' is not a free glyph" % g)
			continue
		if out.has(g):
			_add(problems, strict, "@def glyph '%s' is bound twice" % g)
			continue
		if not DEF_KEYS.has(base):
			_add(problems, strict, "@def '%s': base '%s' takes no parameters" % [line, base])
			continue
		var params := {}
		for i in range(2, bits.size()):
			var kv: PackedStringArray = bits[i].split("=", true, 1)
			if kv.size() != 2 or kv[1].is_empty():
				_add(problems, strict, "@def '%s': '%s' is not key=value" % [g, bits[i]])
				continue
			var key := kv[0]
			var value := kv[1]
			if not DEF_KEYS[base].has(key):
				_add(problems, strict, "@def '%s': unknown key '%s' for base '%s' (allowed: %s)" % [g, key, base,
						", ".join(DEF_KEYS[base])])
				continue
			if params.has(key):
				_add(problems, strict, "@def '%s': key '%s' given twice" % [g, key])
			if key in NUMBER_KEYS:
				if not value.is_valid_float() or float(value) < 0.0 or (key == "period" and float(value) <= 0.0):
					_add(problems, strict, "@def '%s': %s=%s is not a number >= 0" % [g, key, value])
					continue
				params[key] = float(value)
			elif ENUM_KEYS.has(key):
				if not ENUM_KEYS[key].has(value):
					_add(problems, strict, "@def '%s': %s=%s (allowed: %s)" % [g, key, value, "|".join(ENUM_KEYS[key])])
					continue
				params[key] = (value == "1") if key == "persist" else value
			elif not _is_name(value):
				_add(problems, strict, "@def '%s': %s=%s is not a name (a-z first, then a-z, 0-9, _)" % [g, key, value])
				continue
			else:
				if key == "id" and stage != "" and not value.begins_with(stage + "_"):
					_add(problems, strict, "@def '%s': tank id '%s' does not start with '%s_'" % [g, value, stage])
				params[key] = value
		out[g] = {"base": base, "params": params}
	return out


static func _is_name(s: String) -> bool:
	if s.is_empty() or not "abcdefghijklmnopqrstuvwxyz".contains(s[0]):
		return false
	for ch in s:
		if not "abcdefghijklmnopqrstuvwxyz0123456789_".contains(ch):
			return false
	return true


## Unknown glyphs, free glyphs without a binding and misplaced digits: one problem per
## glyph, naming its first cell.
static func _check_glyphs(rows: PackedStringArray, alts: Array, defs: Dictionary, stage: String,
		problems: Array, strict: bool) -> void:
	var bound := {}
	for a in alts:
		bound[a.glyph] = true
		for v in [a.before, a.after]:
			if v.length() == 1 and not FIXED.contains(v) and not CAPSULES.contains(v) and not defs.has(v):
				_add(problems, strict, "@alt %s %s: '%s' is neither a fixed glyph nor a @def glyph" % [a.glyph, a.req, v])
	for g in defs:
		bound[g] = true
	var seen := {}
	var order := []
	for y in rows.size():
		var r := rows[y]
		for x in r.length():
			var ch := r[x]
			if FIXED.contains(ch) or bound.has(ch):
				continue
			var text := ""
			if CAPSULES.contains(ch):
				if not stage in NO_DIGIT_STAGES:
					continue
				text = "capsule digit '%s' in %s (no capsule lives there)" % [ch, stage]
			elif "09".contains(ch):
				text = "digit '%s' is not a capsule" % ch
			elif is_free(ch):
				text = "free glyph '%s' used without a @def or @alt binding" % ch
			else:
				text = "unknown glyph '%s'" % ch.c_escape()
			if seen.has(ch):
				seen[ch].count += 1
			else:
				seen[ch] = {"text": text, "x": x, "y": y, "count": 1}
				order.append(ch)
	for ch in order:
		var s: Dictionary = seen[ch]
		var more: String = "" if s.count == 1 else " (%d cells)" % s.count
		_add(problems, strict, "%s at (%d,%d)%s" % [s.text, s.x, s.y, more])


# --- lint on a built level ------------------------------------------------------------

## Problems that need the built map: device phases (format 2), mover sweeps (E4), the
## back-wall seam at @sky_floor (E2a), windows below it (E2b), cover over solids (E3),
## switch and gate groups (E6), the hopper (E10). `level` is a built level.gd.
static func lint_level(level, problems: Array) -> void:
	var strict: bool = level.format >= 2
	if strict:
		_lint_phases(level, problems)
	else:
		_lint_legacy(level, problems)
	_lint_attached(level, problems, strict)
	_lint_movers(level, problems, strict)
	_lint_groups(level, problems, strict)
	var sky: int = level.sky_floor
	for r in level.back_lines:
		if r > sky and level.back_lines[r].contains("_"):
			_add(problems, strict, ";B| window '_' under map row %d is below @sky_floor %d" % [r, sky])
	for c in level.cover_cells:
		if level.is_solid(c.x, c.y):
			_add(problems, false, ";F| cover over a solid cell at (%d,%d) does nothing" % [c.x, c.y])
			break
	if level.back_auto and sky + 1 < level.height:
		var seam := 0
		var first := -1
		for x in level.width:
			if level.is_exterior(x, sky) and level.has_back_wall(x, sky + 1):
				seam += 1
				if first < 0:
					first = x
		if seam > 0:
			_add(problems, false, "@sky_floor %d: open sky sits on back wall in %d columns (first (%d,%d)): a hard seam"
					% [sky, seam, first, sky])
	if level.has_glyph("j"):
		_add(problems, false, "'j' hopper (E10) is not built yet: it spawns a walker")


## A format 1 map that uses redesign syntax is a new map that forgot `; @format 2`
## (format 1 would quietly keep the roof strip, scan-order phases and warnings-only
## lint): an error even though format 1 problems are otherwise warnings.
static func _lint_legacy(level, problems: Array) -> void:
	var used := []
	if not level.meta.get("defs", []).is_empty():
		used.append("@def")
	if not level.cover_cells.is_empty():
		used.append(";F|")
	if not level.back_lines.is_empty():
		used.append(";B|")
	for ch in NEW_GLYPHS:
		if level.has_glyph(ch):
			used.append("'%s'" % ch)
	if not used.is_empty():
		problems.append({"error": true, "text": "a format 1 map uses redesign syntax (%s): start it with '; @format 2'"
				% ", ".join(used)})


## E7 / E8: spikes and ceiling turrets sit against the solid they are attached to
## ('^' floor below, 'A' ceiling above, '[' wall on the left, ']' on the right, 'r'
## ceiling above). A swapped '[' / ']' would put the lethal strip on the open side.
## Off the map counts as solid (E1).
static func _lint_attached(level, problems: Array, strict: bool) -> void:
	var seen := {}
	var order := []
	for y in level.height:
		for x in level.width:
			var c: String = level.cell(x, y)
			if not ATTACHED.has(c):
				continue
			var n: Vector2i = Vector2i(x, y) + ATTACHED[c]
			var off: bool = n.x < 0 or n.y < 0 or n.x >= level.width or n.y >= level.height
			if off or level.is_solid(n.x, n.y):
				continue
			if seen.has(c):
				seen[c].count += 1
			else:
				seen[c] = {"at": Vector2i(x, y), "count": 1}
				order.append(c)
	for c in order:
		var s: Dictionary = seen[c]
		var more: String = "" if s.count == 1 else " (%d cells)" % s.count
		_add(problems, strict, "'%s' at (%d,%d) has no solid %s to hang on%s" % [c, s.at.x, s.at.y,
				SIDE_NAMES[ATTACHED[c]], more])


## Format 2: every clocked device carries an explicit phase (E4): a plain glyph cannot,
## so each emitter, mover, hologram and electric floor of a format 2 map is a `@def`.
static func _lint_phases(level, problems: Array) -> void:
	var missing := {}
	var order := []
	for y in level.height:
		for x in level.width:
			if not CLOCKED.has(level.cell(x, y)) or level.params_at(x, y).has("phase"):
				continue
			var key: String = level.src_cell(x, y)
			if not missing.has(key):
				missing[key] = Vector2i(x, y)
				order.append(key)
	for key in order:
		_add(problems, true, "'%s' at (%d,%d) has no explicit phase (E4: give it a @def ... phase=)" % [key,
				missing[key].x, missing[key].y])


## E4 mover rule: a mover's sweep (its run moved by +-amp) plus the 2 rows above it for
## a rider (body 26 px and 6 px of head room) stays clear of solids, devices, lethal
## cells, enemy spawns and the sweeps of other movers.
static func _lint_movers(level, problems: Array, strict: bool) -> void:
	var sweeps: Array = level.mover_sweeps()
	for i in sweeps.size():
		var s: Dictionary = sweeps[i]
		var found := ""
		for cy in range(s.space.position.y, s.space.end.y):
			for cx in range(s.space.position.x, s.space.end.x):
				var at := Vector2i(cx, cy)
				if s.own.has_point(at):
					continue
				var c: String = level.cell(cx, cy)
				if cy < 0 and level.format >= 2:
					found = "the sealed roof at (%d,%d)" % [cx, cy]
				elif SWEEP_BLOCKERS.contains(c):
					found = "'%s' at (%d,%d)" % [c, cx, cy]
				else:
					for j in sweeps.size():
						if j != i and sweeps[j].sweep.has_point(at):
							found = "the sweep of the mover at (%d,%d)" % [sweeps[j].own.position.x, sweeps[j].own.position.y]
							break
				if found != "":
					break
			if found != "":
				break
		if found != "":
			_add(problems, strict, "mover at (%d,%d), amp %s tiles, sweeps into %s (E4: amp = (span - width) / 2, 2 free rows above for a rider)"
					% [s.own.position.x, s.own.position.y, str(snappedf(s.amp / 16.0, 0.01)), found])


## E6: a gate group without a switch is a wall for good; a switch group that opens
## nothing is a stray.
static func _lint_groups(level, problems: Array, strict: bool) -> void:
	var switches: Dictionary = level.switch_groups()
	var gates: Dictionary = level.gate_groups()
	var cuts: Dictionary = level.cut_groups()
	for g in gates:
		if not switches.has(g):
			_add(problems, strict, "gate group '%s' (first gate at (%d,%d)) has no switch" % [g, gates[g].x, gates[g].y])
	for g in cuts:
		if not switches.has(g):
			_add(problems, strict, "cut=%s (first device at (%d,%d)) names a group without a switch" % [g, cuts[g].x, cuts[g].y])
	for g in switches:
		if not gates.has(g) and not cuts.has(g):
			_add(problems, false, "switch group '%s' (first switch at (%d,%d)) opens no gate and cuts no device"
					% [g, switches[g].x, switches[g].y])
