extends RefCounted
## A stage file as the level validator reads it: grid rows, `;F|` / `;B|` overlay lines,
## header keys (the engine's and the bible's section 4.2 declarations), a lint, and
## resolved layouts (BEFORE / AFTER `@alt`, `@def` bases and parameters, cover).
## Syntax reference: levels/README.md (what the engine builds) and refs/levels/BIBLE.md
## sections 3-4. Like the engine (map_format.gd), a `; @format 2` map's syntax problems
## are errors and an older map's are warnings, unless it uses redesign syntax (a new map
## that forgot the header). Declaration problems (`@route`, `@shortcut`, `@exam`,
## `@beam`, `@crawl`) are errors in either format: they are the validator's own input.

const Glyphs = preload("res://tools/levels/glyphs.gd")

var path := ""
var id := ""
var meta := {}
## The file as read (check 0 hands it to the engine's own lint).
var source := ""
## 1 (legacy) or 2 (`; @format 2`), as map_format.gd reads it.
var format := 1
## Map rows exactly as written (trailing CR removed).
var rows := PackedStringArray()
## 1-based file line of each map row.
var row_lines := PackedInt32Array()
## row index -> overlay string (E3 cover, E2b back props).
var cover_rows := {}
var back_rows := {}
var width := 0
var height := 0
## [{glyph, req, before, after, line}]
var alts: Array = []
## glyph -> {base, params: {}, line}
var defs := {}
var routes: Array = []
var shortcuts: Array = []
var exams: Array = []
var beams: Array = []
var crawls: Array = []
var changes: Array = []
## [{severity: "error"|"warning", line, msg}]
var lint: Array = []
## Indices of lint lines that are declaration problems (never demoted in format 1).
var _decl := {}


static func load_file(p: String):
	var m = new()
	m.path = p
	m.parse(FileAccess.get_file_as_string(p))
	return m


static func from_text(text: String, p := "<text>"):
	var m = new()
	m.path = p
	m.parse(text)
	return m


func _err(line: int, msg: String) -> void:
	lint.append({"severity": "error", "line": line, "msg": msg})


func _warn(line: int, msg: String) -> void:
	lint.append({"severity": "warning", "line": line, "msg": msg})


## A problem in a validator declaration: an error in every format.
func _decl_err(line: int, msg: String) -> void:
	_decl[lint.size()] = true
	_err(line, msg)


func errors() -> Array:
	return lint.filter(func(l): return l.severity == "error")


# --- parsing --------------------------------------------------------------------------------

func parse(text: String) -> void:
	source = text
	var lines := text.split("\n")
	var last_kind := ""   # "row", "overlay", "header", "comment", "blank"
	var seen_row := false
	var blank_rows := []
	for i in lines.size():
		var raw: String = lines[i].trim_suffix("\r")
		var ln := i + 1
		if raw.begins_with(";F|") or raw.begins_with(";B|"):
			if last_kind != "row" and last_kind != "overlay":
				_err(ln, "overlay line not directly under a map row")
			var body := raw.substr(3)
			var target := rows.size() - 1
			if target < 0:
				continue
			var table: Dictionary = Glyphs.COVER_GLYPHS if raw[1] == "F" else Glyphs.BACK_GLYPHS
			for k in body.length():
				if not table.has(body[k]):
					_err(ln, "(%d,%d): overlay glyph '%s' is not in the %s alphabet" % [k, target, body[k], "cover" if raw[1] == "F" else "back"])
			if raw[1] == "F":
				if cover_rows.has(target):
					_err(ln, "second ;F| line for map row %d" % target)
				cover_rows[target] = body
			else:
				if back_rows.has(target):
					_err(ln, "second ;B| line for map row %d" % target)
				back_rows[target] = body
			last_kind = "overlay"
			continue
		if raw.begins_with(";"):
			if raw.begins_with("; @"):
				_header(raw.substr(3), ln)
				last_kind = "header"
			else:
				last_kind = "comment"
			continue
		var stripped := raw.strip_edges()
		if stripped.begins_with(";"):
			_err(ln, "header / comment line not at column 0 (it also becomes a map row)")
		if stripped.is_empty():
			if seen_row:
				blank_rows.append([rows.size(), ln])
			elif not raw.is_empty() or last_kind == "header":
				pass
			rows.append(raw)
			row_lines.append(ln)
			last_kind = "blank"
			continue
		seen_row = true
		rows.append(raw)
		row_lines.append(ln)
		last_kind = "row"
	# The engine drops only trailing blank rows; leading or interior ones become rows.
	while rows.size() > 0 and rows[rows.size() - 1].strip_edges().is_empty():
		rows.remove_at(rows.size() - 1)
		row_lines.remove_at(row_lines.size() - 1)
	for b in blank_rows:
		if b[0] < rows.size():
			_err(b[1], "blank line inside the grid becomes an empty row %d" % b[0])
	var first_blank := 0
	while first_blank < rows.size() and rows[first_blank].strip_edges().is_empty():
		_err(row_lines[first_blank], "blank line before the grid becomes row %d" % first_blank)
		first_blank += 1
	height = rows.size()
	width = 0
	for r in rows:
		width = maxi(width, r.length())
	id = meta.get("id", "")
	var fmt := str(meta.get("format", "1"))
	format = int(fmt) if fmt.is_valid_int() else 1
	_lint_rows()
	_legacy_severity()


func _header(body: String, ln: int) -> void:
	var space := body.find(" ")
	if space <= 0:
		_warn(ln, "header key without a value: @" + body)
		return
	var key := body.substr(0, space)
	var value := body.substr(space + 1).strip_edges()
	match key:
		"alt":
			var bits := value.split(" ", false)
			if bits.size() < 4:
				_err(ln, "@alt needs <glyph> <requirement> <before> <after>")
				return
			if bits[0].length() != 1 or bits[2].length() != 1 or bits[3].length() != 1:
				_err(ln, "@alt glyph, before and after must be single characters (a longer target shifts the row)")
			alts.append({"glyph": bits[0], "req": bits[1], "before": bits[2], "after": bits[3], "line": ln})
		"def":
			var bits := value.split(" ", false)
			if bits.size() < 2:
				_err(ln, "@def needs <glyph> <base> [key=value ...]")
				return
			var g: String = bits[0]
			var base: String = bits[1]
			if not Glyphs.is_free(g):
				_err(ln, "@def glyph '%s' is not a free glyph" % g)
			if not Glyphs.DEF_KEYS.has(base):
				_err(ln, "@def base '%s' takes no parameters (E4 bases: %s)" % [base, " ".join(Glyphs.DEF_KEYS.keys())])
			var params := {}
			for k in range(2, bits.size()):
				var kv: PackedStringArray = bits[k].split("=", true, 1)
				if kv.size() != 2 or kv[0].is_empty():
					_err(ln, "@def parameter '%s' is not key=value" % bits[k])
					continue
				if Glyphs.DEF_KEYS.has(base) and not Glyphs.DEF_KEYS[base].has(kv[0]):
					_err(ln, "@def key '%s' is unknown for base '%s'" % [kv[0], base])
				params[kv[0]] = kv[1]
			if defs.has(g):
				_err(ln, "glyph '%s' defined twice" % g)
			defs[g] = {"base": base, "params": params, "line": ln}
		"change":
			changes.append(value)
		"route":
			routes.append(_parse_route(value, ln))
		"shortcut":
			shortcuts.append(_parse_shortcut(value, ln))
		"exam":
			exams.append(_parse_exam(value, ln))
		"beam":
			beams.append(_parse_beam(value, ln))
		"crawl":
			var rect = _rect(value)
			if rect == null:
				_decl_err(ln, "@crawl needs <c0,r0>-<c1,r1>")
			else:
				crawls.append(rect)
		_:
			if meta.has(key):
				_warn(ln, "header @%s given twice (the last wins)" % key)
			meta[key] = value


## "key=value" words after the positional ones.
func _kv(words: PackedStringArray, from: int) -> Dictionary:
	var out := {}
	for k in range(from, words.size()):
		var kv: PackedStringArray = words[k].split("=", true, 1)
		if kv.size() == 2:
			out[kv[0]] = kv[1]
	return out


static func cell_of(s: String):
	var t := s.strip_edges().trim_prefix("(").trim_suffix(")")
	var bits := t.split(",")
	if bits.size() != 2 or not bits[0].strip_edges().is_valid_int() or not bits[1].strip_edges().is_valid_int():
		return null
	return Vector2i(int(bits[0]), int(bits[1]))


## "<c0,r0>-<c1,r1>" -> inclusive Rect2i, or null.
func _rect(s: String):
	var t := s.strip_edges()
	var cut := t.find(")-(")
	var a: String
	var b: String
	if cut >= 0:
		a = t.substr(0, cut + 1)
		b = t.substr(cut + 2)
	else:
		var bits := t.split("-")
		if bits.size() != 2:
			return null
		a = bits[0]
		b = bits[1]
	var p0 = cell_of(a)
	var p1 = cell_of(b)
	if p0 == null or p1 == null:
		return null
	var lo := Vector2i(mini(p0.x, p1.x), mini(p0.y, p1.y))
	var hi := Vector2i(maxi(p0.x, p1.x), maxi(p0.y, p1.y))
	return Rect2i(lo, hi - lo + Vector2i.ONE)


func _parse_route(value: String, ln: int) -> Dictionary:
	var w := value.split(" ", false)
	var r := {"line": ln, "name": "", "target": "", "keys": [], "keys_text": "", "type": "", "hidden": "",
			"exit": "walk", "ok": false}
	if w.size() < 3:
		_decl_err(ln, "@route needs <name> <target> keys=<expr>")
		return r
	r.name = w[0]
	r.target = w[1]
	var kv := _kv(w, 2)
	if not kv.has("keys"):
		_decl_err(ln, "@route %s has no keys=" % r.name)
		return r
	r.keys_text = kv.keys
	var parsed = parse_keys(kv.keys)
	if parsed is String:
		_decl_err(ln, "@route %s keys: %s" % [r.name, parsed])
		return r
	r.keys = parsed
	r.type = kv.get("type", "")
	r.hidden = kv.get("hidden", "")
	if r.hidden != "" and not r.hidden in ["covered", "teased", "open"]:
		_decl_err(ln, "@route %s hidden= must be covered, teased or open" % r.name)
	r.exit = kv.get("exit", "walk")
	if not r.exit in ["walk", "lethal"]:
		_decl_err(ln, "@route %s exit= must be walk or lethal" % r.name)
	for letter in r.type.split("+", false):
		if not letter in ["A", "B", "D", "E", "F", "G", "H", "I", "J", "K", "T"]:
			_decl_err(ln, "@route %s type '%s' is not in the section 5 taxonomy" % [r.name, letter])
	r.ok = true
	return r


const ATOMS := ["ANY", "SABLE", "ECHO_HOVER", "ECHO_CRAWL", "IX_BRAVE", "IX_DEFENSE", "IX_BOOST", "IX_ULT", "IX_DRILL"]


## keys=<expr>: OR of AND terms -> [[atom, ...], ...] (atoms: names above or "FLAG:<req>"),
## or an error string.
static func parse_keys(expr: String):
	var terms := []
	for t in expr.split("|"):
		var term := []
		for a in t.split("+"):
			var atom := a.strip_edges()
			if atom.begins_with("FLAG(") and atom.ends_with(")"):
				var req := atom.substr(5, atom.length() - 6)
				if req.is_empty():
					return "empty FLAG()"
				term.append("FLAG:" + req)
			elif atom in ATOMS:
				term.append(atom)
			else:
				return "unknown atom '%s'" % atom
		if term.is_empty():
			return "empty term"
		terms.append(term)
	return terms


func _parse_shortcut(value: String, ln: int) -> Dictionary:
	var w := value.split(" ", false)
	var s := {"line": ln, "name": w[0] if w.size() > 0 else "", "groups": [], "near": null, "skip": [], "ok": false}
	var kv := _kv(w, 1)
	if not kv.has("groups") or not kv.has("near") or not kv.has("skip"):
		_decl_err(ln, "@shortcut needs groups=, near= and skip=")
		return s
	s.groups = Array(kv.groups.split(",", false))
	s.near = cell_of(kv.near)
	if s.near == null:
		_decl_err(ln, "@shortcut near= is not <col,row>")
		return s
	for part in kv.skip.split(";", false):
		var rr = _rect(part)
		if rr == null:
			_decl_err(ln, "@shortcut skip part '%s' is not <c0,r0>-<c1,r1>" % part)
			return s
		s.skip.append(rr)
	s.ok = true
	return s


func _parse_exam(value: String, ln: int) -> Dictionary:
	var w := value.split(" ", false)
	var e := {"line": ln, "name": w[0] if w.size() > 0 else "", "target": w[1] if w.size() > 1 else "",
			"entry": null, "via": [], "ok": false}
	var kv := _kv(w, 2)
	if not kv.has("entry") or not kv.has("via"):
		_decl_err(ln, "@exam needs <name> <target> entry= via=")
		return e
	e.entry = cell_of(kv.entry)
	if e.entry == null:
		_decl_err(ln, "@exam entry= is not <col,row>")
		return e
	for part in kv.via.split(";", false):
		var rr = _rect(part)
		if rr == null:
			_decl_err(ln, "@exam via part '%s' is not <c0,r0>-<c1,r1> (name the cells, not the girders)" % part)
			return e
		e.via.append(rr)
	e.ok = true
	return e


func _parse_beam(value: String, ln: int) -> Dictionary:
	var w := value.split(" ", false)
	var b := {"line": ln, "emitter": null, "mirrors": [], "ok": false}
	if w.size() < 2:
		_decl_err(ln, "@beam needs <emitter col,row> mirrors=<col,row><glyph>[;...]")
		return b
	b.emitter = cell_of(w[0])
	var kv := _kv(w, 1)
	if b.emitter == null or not kv.has("mirrors"):
		_decl_err(ln, "@beam needs <emitter col,row> mirrors=")
		return b
	for part in kv.mirrors.split(";", false):
		var p: String = part.strip_edges()
		if p.length() < 4:
			_decl_err(ln, "@beam mirror '%s' is not <col,row><glyph>" % p)
			return b
		var g := p.substr(p.length() - 1)
		var c = cell_of(p.substr(0, p.length() - 1))
		if c == null or not g in ["/", "\\"]:
			_decl_err(ln, "@beam mirror '%s' is not <col,row></ or \\>" % p)
			return b
		b.mirrors.append([c, g])
	b.ok = true
	return b


func _lint_rows() -> void:
	var bound := {}
	for a in alts:
		if bound.has(a.glyph):
			_err(a.line, "glyph '%s' bound twice (@alt)" % a.glyph)
		bound[a.glyph] = "alt"
		if not Glyphs.is_free(a.glyph):
			_err(a.line, "@alt placeholder '%s' is not a free glyph" % a.glyph)
	for g in defs:
		if bound.has(g):
			_err(defs[g].line, "glyph '%s' is both an @alt placeholder and an @def glyph" % g)
		bound[g] = "def"
	var training_or_eden: bool = id in ["training", "final_eden_core"]
	var unknown := {}
	var stand_ins := {}
	for y in rows.size():
		var r: String = rows[y]
		var ln: int = row_lines[y]
		if r.length() != width and not r.strip_edges().is_empty():
			_err(ln, "row %d is %d wide, the map is %d (ragged rows are padded with air)" % [y, r.length(), width])
		if r.length() > 0 and r[r.length() - 1] in [" ", "\t"]:
			_err(ln, "row %d has trailing whitespace (it widens the map)" % y)
		for x in r.length():
			var g := r[x]
			if g == " " or g == "\t":
				_err(ln, "(%d,%d): whitespace in the grid" % [x, y])
				continue
			if g in ["0", "9"]:
				_err(ln, "(%d,%d): digit '%s' is no capsule" % [x, y, g])
			elif training_or_eden and Glyphs.CAPSULE_HALF.has(g):
				_err(ln, "(%d,%d): capsule digit in %s (none allowed)" % [x, y, id])
			if Glyphs.is_fixed(g):
				if Glyphs.STAND_INS.has(g):
					stand_ins[g] = true
				continue
			if not bound.has(g) and not unknown.has(g):
				unknown[g] = true
				_err(ln, "(%d,%d): glyph '%s' is not fixed and has no @alt / @def binding (the engine draws it as air)" % [x, y, g])
	for y in cover_rows:
		if (cover_rows[y] as String).length() > width:
			_err(row_lines[y] + 1, "cover overlay wider than the map")
	for y in back_rows:
		if (back_rows[y] as String).length() > width:
			_err(row_lines[y] + 1, "back overlay wider than the map")
		for k in (back_rows[y] as String).length():
			if back_rows[y][k] == "_" and y > int(meta.get("sky_floor", "27")):
				_err(row_lines[y] + 1, "(%d,%d): window '_' below @sky_floor" % [k, y])
	for g in stand_ins:
		_warn(0, "glyph '%s': %s (validated as specified)" % [g, Glyphs.STAND_INS[g]])


## map_format.gd's rule: a format 1 (legacy) map's syntax problems are warnings, unless
## it uses redesign syntax (`@def`, `;F|`, `;B|` or a redesign glyph), which makes it a
## new map that forgot `; @format 2`: then they stay errors, and that is one more.
func _legacy_severity() -> void:
	if format >= 2:
		return
	var used := []
	if not defs.is_empty():
		used.append("@def")
	if not cover_rows.is_empty():
		used.append(";F|")
	if not back_rows.is_empty():
		used.append(";B|")
	var glyphs := ""
	for r in rows:
		glyphs += r
	for a in alts:
		glyphs += a.before + a.after
	for ch in Glyphs.MapFormat.NEW_GLYPHS:
		if glyphs.contains(ch):
			used.append("'%s'" % ch)
	if not used.is_empty():
		_err(0, "a format 1 map uses redesign syntax (%s): start it with '; @format 2'" % ", ".join(used))
		return
	for i in lint.size():
		if lint[i].severity == "error" and not _decl.has(i):
			lint[i].severity = "warning"
			lint[i].msg += " (format 1: a warning)"


# --- layouts ---------------------------------------------------------------------------------

## Requirements named by any @alt line, in file order.
func alt_requirements() -> Array:
	var out := []
	for a in alts:
		if not out.has(a.req):
			out.append(a.req)
	return out


## The grid after @alt (`met[req] == true` -> after) and @def resolution.
func layout(met: Dictionary):
	var lay = Layout.new()
	lay.width = width
	lay.height = height
	lay.map = self
	var resolved := PackedStringArray()
	for r in rows:
		resolved.append(r)
	lay.alt_cells = {}
	for a in alts:
		var to: String = a.after if met.get(a.req, false) else a.before
		for y in resolved.size():
			var r: String = resolved[y]
			if r.contains(a.glyph):
				for x in r.length():
					if r[x] == a.glyph:
						lay.alt_cells[Vector2i(x, y)] = a.req
				resolved[y] = r.replace(a.glyph, to)
	lay.raw = resolved
	lay.base = PackedByteArray()
	lay.base.resize(width * height)
	lay.base.fill(46)  # '.'
	lay.param = PackedInt32Array()
	lay.param.resize(width * height)
	lay.param.fill(-1)
	lay.cover = PackedByteArray()
	lay.cover.resize(width * height)
	lay.back = PackedByteArray()
	lay.back.resize(width * height)
	lay.defglyph = {}
	var def_index := {}
	for g in defs:
		def_index[g] = lay.params.size()
		lay.params.append(defs[g].params.merged({"glyph": g}))
	for y in height:
		var r: String = resolved[y]
		for x in mini(r.length(), width):
			var g := r[x]
			var i := y * width + x
			if defs.has(g):
				lay.base[i] = (defs[g].base as String).unicode_at(0)
				lay.param[i] = def_index[g]
				lay.defglyph[Vector2i(x, y)] = g
			elif Glyphs.is_fixed(g):
				lay.base[i] = g.unicode_at(0)
			else:
				lay.base[i] = 46  # unbound free glyph: air, as the engine does
		if cover_rows.has(y):
			var c: String = cover_rows[y]
			for x in mini(c.length(), width):
				if c[x] == "%" or c[x] == "&":
					lay.cover[y * width + x] = 1
		if back_rows.has(y):
			var b: String = back_rows[y]
			for x in mini(b.length(), width):
				lay.back[y * width + x] = b.unicode_at(x)
	return lay


class Layout:
	extends RefCounted
	var map
	var width := 0
	var height := 0
	## Rows after @alt (raw glyphs, @def glyphs still letters).
	var raw := PackedStringArray()
	## Base glyph code per cell after @def.
	var base := PackedByteArray()
	## Index into `params` per cell (-1 = none).
	var param := PackedInt32Array()
	var params: Array = []
	var cover := PackedByteArray()
	var back := PackedByteArray()
	## Vector2i -> requirement for cells an @alt placeholder occupied.
	var alt_cells := {}
	## Vector2i -> @def glyph letter.
	var defglyph := {}

	func g(x: int, y: int) -> String:
		if x < 0 or y < 0 or x >= width or y >= height:
			return ""
		return String.chr(base[y * width + x])

	func p(x: int, y: int) -> Dictionary:
		if x < 0 or y < 0 or x >= width or y >= height:
			return {}
		var k := param[y * width + x]
		return params[k] if k >= 0 else {}

	func covered(x: int, y: int) -> bool:
		return x >= 0 and y >= 0 and x < width and y < height and cover[y * width + x] != 0

	func cells_of(glyph: String) -> Array:
		var out := []
		var code := glyph.unicode_at(0)
		for i in base.size():
			if base[i] == code:
				out.append(Vector2i(i % width, i / width))
		return out
