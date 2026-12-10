extends SceneTree
## Numbers behind the rig contact sheets (tools/sprites/rig_sheets.gd), measured on the
## exported data with rig_metrics.gd (headless):
##   godot --headless --path game -s res://tools/sprites/rig_scan.gd -- [--only=ix:defense,sable]
##       [--frames] [--json=/abs/out.json]
## Per variant: the floor contact of every grounded animation (lowest drawn point, +
## below the floor; worst frame and the part that is lowest there), the largest gap at
## the limb joints, the head part's box per animation (size and jumps between
## neighbouring frames), and with --frames every frame's line.

const M = preload("res://tools/sprites/rig_metrics.gd")

var _only := []
var _frames := false
var _json := ""


func _init() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			_only = Array(a.substr(7).split(","))
		elif a == "--frames":
			_frames = true
		elif a.begins_with("--json="):
			_json = a.substr(7)
	var report := {}
	for id in ["ix", "sable", "echo"]:
		var rig: Dictionary = M.rig(id)
		for v in rig.variants:
			if not (_only.is_empty() or _only.has(id) or _only.has("%s:%s" % [id, v])):
				continue
			report["%s:%s" % [id, v]] = _scan(id, String(v), rig)
	if _json != "":
		var f := FileAccess.open(_json, FileAccess.WRITE)
		f.store_string(JSON.stringify(report, "\t"))
		f.close()
	quit(0)


func _scan(id: String, v: String, rig: Dictionary) -> Dictionary:
	var e: Dictionary = rig.rigs[v]
	var tex := M.part_texels(e, M.atlas(id, e))
	var out := {"floor": {}, "gaps": {}, "head": {}}
	print("== %s %s (density %.3f)" % [id, v, float(e.density)])
	var head_i := -1
	for i in e.parts.size():
		if e.parts[i].name == "head":
			head_i = i
	for name in rig.anims:
		var a: Dictionary = rig.anims[name]
		var worst := 0.0
		var worst_at := ""
		var lows := []
		var gap := 0.0
		var gap_at := ""
		var hsize := []
		var hjump := 0.0
		var prev_head := Rect2()
		for i in a.frames.size():
			var f := int(a.frames[i])
			var lo: Array = M.lowest(e, tex, f)
			lows.append(snappedf(lo[0], 0.01))
			if absf(lo[0]) > absf(worst):
				worst = lo[0]
				worst_at = "[%d] %s" % [i, lo[1]]
			var g: Dictionary = M.joint_gaps(e, f)
			for k in g:
				if g[k] > gap:
					gap = g[k]
					gap_at = "[%d] %s" % [i, k]
			if head_i >= 0:
				var hb := M.frame_box(e, tex, f, ["head"])
				hsize.append([snappedf(hb.size.x, 0.01), snappedf(hb.size.y, 0.01)])
				if i > 0:
					hjump = maxf(hjump, maxf(absf(hb.size.x - prev_head.size.x), absf(hb.size.y - prev_head.size.y)))
				prev_head = hb
			if _frames:
				var pl: Dictionary = M.part_lows(e, tex, f)
				var parts := []
				for k in pl:
					if pl[k] > -1.0:
						parts.append("%s %.2f" % [k, pl[k]])
				print("   %s[%d] f%d low %.2f (%s) gaps %s | %s" % [name, i, f, lo[0], lo[1], _fmt(g), ", ".join(parts)])
		var grounded: bool = M.GROUNDED.has(name)
		out.floor[name] = {"lows": lows, "grounded": grounded}
		out.gaps[name] = snappedf(gap, 0.01)
		out.head[name] = {"sizes": hsize, "jump": snappedf(hjump, 0.01)}
		var flag := ""
		if grounded and absf(worst) > 0.5:
			flag = "  <-- FLOOR"
		print("  %-18s %s low %s worst %.2f %s; joint gap %.2f %s; head size jump %.2f%s" % [name,
				"G" if grounded else " ", str(lows), worst, worst_at, gap, gap_at, hjump, flag])
	return out


static func _fmt(g: Dictionary) -> String:
	var s := []
	for k in g:
		s.append("%s %.2f" % [k, g[k]])
	return ", ".join(s)
