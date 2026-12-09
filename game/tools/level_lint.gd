extends SceneTree
## Lints stage files (E1, scripts/level/map_format.gd): unknown and unbound glyphs,
## ragged / blank rows, trailing whitespace, misplaced headers, malformed `@alt` and
## `@def`, glyphs in two roles, digits in training or Eden, overlay lines, device phases,
## mover sweeps, switch groups, the @sky_floor seam. A map with `@alt` lines is linted in
## both layouts (every requirement unmet, then every one met).
##   godot --headless --path game -s res://tools/level_lint.gd [-- <stage id | /abs/file.txt> ...]
## Problems of a `; @format 2` map are errors (exit code 1); those of an older map are
## warnings, except redesign syntax in it (a new map that forgot `; @format 2`), and
## each such map gets a loud note. Prints the free glyphs a map may bind.

const Level = preload("res://scripts/level/level.gd")
const MapFormat = preload("res://scripts/level/map_format.gd")


func _initialize() -> void:
	var wanted: Array = Array(OS.get_cmdline_user_args())
	var files := []
	for meta in Level.load_registry("res://levels"):
		if wanted.is_empty() or wanted.has(meta.id):
			files.append([meta.id, meta.path])
	for arg in wanted:
		if arg.ends_with(".txt"):
			files.append([arg.get_file(), arg])
	var errors := 0
	var warnings := 0
	for f in files:
		var text := FileAccess.get_file_as_string(f[1])
		var meta := MapFormat.parse_meta(text)
		var seen := {}
		var lines := []
		var layouts := [Callable()]
		if not meta.get("alts", []).is_empty():
			layouts.append(func(_req: String) -> bool: return true)
		for cond in layouts:
			var lv = Level.new()
			lv.stage_id = meta.get("id", "")
			lv.condition = cond
			lv.report_errors = false
			lv.load_from_text(text)
			for p in lv.lint():
				if seen.has(p.text):
					continue
				seen[p.text] = true
				lines.append(p)
			lv.free()
		var fmt := str(meta.get("format", "1"))
		var e := lines.filter(func(p): return p.error).size()
		errors += e
		warnings += lines.size() - e
		print("%s (format %s): %s" % [f[0], fmt, "clean" if lines.is_empty() else "%d errors, %d warnings" % [e, lines.size() - e]])
		if fmt != "2":
			print("  note: format 1 (legacy) map: its problems are only warnings and it keeps the old roof strip"
					+ " and scan-order phases. A new or rewritten map starts with '; @format 2'.")
		for p in lines:
			print("  %s %s" % ["ERROR:" if p.error else "warning:", p.text])
	print("free glyphs for @def / @alt: %s" % MapFormat.free_glyphs())
	print("%d files, %d errors, %d warnings" % [files.size(), errors, warnings])
	quit(1 if errors > 0 else 0)
