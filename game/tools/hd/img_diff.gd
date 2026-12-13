extends SceneTree
## Pixel diff of two capture folders (tools only; track T1a). For every PNG name found
## in both folders: changed pixels (any channel differs by more than --tol, default 0),
## their bounding box and the largest channel difference; with --out a mask image per
## changed pair (changed pixels red over a dimmed copy of A). Exit code 1 when any pair
## differs or a file is missing on one side.
##   godot --headless --path game -s res://tools/hd/img_diff.gd -- /abs/a_dir /abs/b_dir [--out=/abs/dir] [--tol=N]
## Used for the before / after proof of plumbing changes (docs/hd/OWNERS.md "Proof") and
## by every track to show what its change touched.


func _initialize() -> void:
	var dirs: Array[String] = []
	var out := ""
	var tol := 0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
		elif a.begins_with("--tol="):
			tol = int(a.trim_prefix("--tol="))
		else:
			dirs.append(a)
	if dirs.size() != 2:
		print("usage: img_diff.gd -- /abs/a_dir /abs/b_dir [--out=/abs/dir] [--tol=N]")
		quit(2)
		return
	if out != "":
		DirAccess.make_dir_recursive_absolute(out)
	var names := {}
	for d in dirs:
		for f in DirAccess.get_files_at(d):
			if f.ends_with(".png"):
				names[f] = true
	var keys := names.keys()
	keys.sort()
	var bad := 0
	var total_changed := 0
	for f in keys:
		var pa: String = dirs[0].path_join(f)
		var pb: String = dirs[1].path_join(f)
		if not FileAccess.file_exists(pa) or not FileAccess.file_exists(pb):
			print("MISSING  %s (only in %s)" % [f, dirs[1] if FileAccess.file_exists(pb) else dirs[0]])
			bad += 1
			continue
		var a := Image.load_from_file(pa)
		var b := Image.load_from_file(pb)
		a.convert(Image.FORMAT_RGBA8)
		b.convert(Image.FORMAT_RGBA8)
		if a.get_size() != b.get_size():
			print("SIZE     %s %s vs %s" % [f, a.get_size(), b.get_size()])
			bad += 1
			continue
		var da := a.get_data()
		var db := b.get_data()
		var w := a.get_width()
		var changed := 0
		var max_d := 0
		var lo := Vector2i(1 << 30, 1 << 30)
		var hi := Vector2i(-1, -1)
		var mask: Image = null
		if da != db:
			if out != "":
				mask = a.duplicate()
				mask.adjust_bcs(0.35, 0.5, 1.0)
			for i in range(0, da.size(), 4):
				var d := maxi(maxi(absi(da[i] - db[i]), absi(da[i + 1] - db[i + 1])),
						maxi(absi(da[i + 2] - db[i + 2]), absi(da[i + 3] - db[i + 3])))
				if d > tol:
					changed += 1
					max_d = maxi(max_d, d)
					var px := Vector2i((i / 4) % w, (i / 4) / w)
					lo = lo.min(px)
					hi = hi.max(px)
					if mask != null:
						mask.set_pixelv(px, Color(1, 0, 0))
		total_changed += changed
		if changed == 0:
			print("SAME     %s" % f)
		else:
			bad += 1
			print("CHANGED  %s  %d px  bbox %s..%s  max channel diff %d" % [f, changed, lo, hi, max_d])
			if mask != null:
				mask.save_png(out.path_join(f.get_basename() + "_diff.png"))
	print("img_diff: %d pairs, %d differ or missing, %d changed px in all" % [keys.size(), bad, total_changed])
	quit(1 if bad > 0 else 0)
