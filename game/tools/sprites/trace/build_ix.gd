extends SceneTree
## Builds IX's part-by-part art at the design sheet's native size (phase 17, D5):
##   godot --headless --path game -s res://tools/sprites/trace/build_ix.gd -- \
##       --sheet=/abs/sheet6.png [--armor=brave] [--check=/abs/dir] [--dry]
## The sheet (the user's six-armor design sheet, 1746 x 1084) stays outside the repo.
## Per armor (ix_spec.gd): the figure is lifted off its panel (extract.gd), cut into
## the rig's parts and every part extended under the parts in front of it (cut.gd),
## then written to res://tools/sprites/art/ in the D4 art format:
##   ix_<armor>_parts.png  every part on its own full canvas, side by side ("parts" order)
##   ix_<armor>.png        all parts composited: the headless body (look-dev)
##   ix_<armor>.json       density, canvas, ground, joints, parts (back to front),
##                         accessories, rigid, muzzle, head_at, head_box (see ix_spec.gd),
##                         source (panel and registration, for reference)
## Printed per armor: pixels that differ between the parts' composite and the figure,
## figure pixels no part holds and part pixels outside the figure (all must be 0).
## --check also writes look-dev renders: <armor>_match.png (sheet | figure over the
## sheet's navy | difference, x2), _light.png (the headless body over a light backdrop,
## x2), _head.png (the removed head's box, head_at and the neck joint, x3), _parts.png
## (every part on a checkerboard), _detail.png (every part cut out, plain and with its
## extension tinted), _owner.png (who owns what, bones and joints, x3), _grid_a /
## _grid_b.png (upper / lower half x4 with a labelled grid, part borders, joints,
## outlines: for placing points by eye), _pose.png and _pose1.._pose4.png (limbs turned
## +-25 degrees about their joints, accessories about their hinges, on a bright
## backdrop; the turned poses also cut out x2) and _figure.png (the extraction over
## magenta).
## --dry skips writing the art files.

const Extract = preload("res://tools/sprites/trace/extract.gd")
const Cut = preload("res://tools/sprites/trace/cut.gd")
const Check = preload("res://tools/sprites/trace/check.gd")
const Spec = preload("res://tools/sprites/trace/ix_spec.gd")

const ART := "res://tools/sprites/art/"


func _init() -> void:
	var sheet_path := ""
	var only := ""
	var check_dir := ""
	var dry := false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--sheet="):
			sheet_path = a.substr(8)
		elif a.begins_with("--armor="):
			only = a.substr(8)
		elif a.begins_with("--check="):
			check_dir = a.substr(8)
		elif a == "--dry":
			dry = true
	if sheet_path == "":
		print("usage: build_ix.gd -- --sheet=/abs/sheet6.png [--armor=name] [--check=/abs/dir] [--dry]")
		quit(1)
		return
	var sheet := Image.load_from_file(sheet_path)
	if sheet == null:
		print("cannot read the sheet: ", sheet_path)
		quit(1)
		return
	sheet.convert(Image.FORMAT_RGBA8)
	for armor in Spec.ARMORS:
		if only == "" or only == armor:
			_build(sheet, armor, check_dir, dry)
	quit()


func _build(sheet: Image, armor: String, check_dir: String, dry: bool) -> void:
	var t0 := Time.get_ticks_msec()
	var spec: Dictionary = Spec.FIGURES[armor]
	var p: Array = spec.panel
	var panel := Rect2i(p[0], p[1], p[2], p[3])
	var ex: Dictionary = Extract.figure(sheet, panel, spec.get("extract", {}))
	var figure: Image = ex.img
	var res: Dictionary = Cut.cut(figure, spec)
	var order: Array = res.order
	var parts: Dictionary = res.parts
	var w := figure.get_width()
	var h := figure.get_height()
	var comp := Check.composite(parts, order)
	# The cut must give the figure back below the head: count the pixels that differ,
	# figure pixels no part holds, and part pixels showing where there is no figure (or
	# where the sheet's head was).
	var head: int = order.find("head")
	var wrong := 0
	var owned := 0
	var removed := 0
	var lost := 0
	var spill := 0
	for y in h:
		for x in w:
			var o: int = res.owner[y * w + x]
			var a := comp.get_pixel(x, y)
			var b := figure.get_pixel(x, y)
			if o == head or o < 0:
				if o == head:
					removed += 1
				elif b.a > 0.0:
					lost += 1
				# (A part allowed into the removed head by `head_reach` may show there.)
				if a.a > 0.0 and (o < 0 or (spec.get("head_reach", {}) as Dictionary).is_empty()):
					spill += 1
			else:
				owned += 1
				# (Blending a soft edge pixel onto nothing may round by one level.)
				if maxf(maxf(absf(a.r - b.r), absf(a.g - b.g)), maxf(absf(a.b - b.b), absf(a.a - b.a))) > 1.5 / 255.0:
					wrong += 1
	var sizes := []
	for name in order:
		var used: Rect2i = parts[name].get_used_rect()
		sizes.append("%s %dx%d+%d" % [name, used.size.x, used.size.y, res.extended[name]])
	print("%s: canvas %dx%d, figure box %s, %d px in parts, %d px of head removed, %d px differ from the figure, %d lost, %d spilt, %d ms" % [
			armor, w, h, ex.rect, owned, removed, wrong, lost, spill, Time.get_ticks_msec() - t0])
	print("   parts (used box + extension px): ", ", ".join(sizes))
	if not dry:
		var dir := ProjectSettings.globalize_path(ART)
		var atlas := Image.create(w * order.size(), h, false, Image.FORMAT_RGBA8)
		atlas.fill(Color(0, 0, 0, 0))
		for i in order.size():
			atlas.blit_rect(parts[order[i]], Rect2i(0, 0, w, h), Vector2i(i * w, 0))
		atlas.save_png(dir.path_join("ix_%s_parts.png" % armor))
		comp.save_png(dir.path_join("ix_%s.png" % armor))
		var f := FileAccess.open(dir.path_join("ix_%s.json" % armor), FileAccess.WRITE)
		f.store_string(JSON.stringify(_json(spec, order, w, h), " ", false) + "\n")
		f.close()
	if check_dir != "":
		var bg: Color = ex.bg
		Check.zoom(Check.match_sheet(sheet.get_region(panel), comp, bg), 2).save_png(check_dir.path_join("%s_match.png" % armor))
		# The headless body over a light backdrop, x2 (no navy halo may show).
		Check.zoom(Check.over(comp, Color(0.85, 0.87, 0.9)), 2).save_png(check_dir.path_join("%s_light.png" % armor))
		# The removed head's box (red), head_at (green) and the neck joint (yellow) over
		# the sheet panel and the headless body, x3.
		var marks := []
		for img in [sheet.get_region(panel), Check.over(comp, Color(0.85, 0.87, 0.9))]:
			marks.append(Check.head_marks(img, spec, 3))
		Check.row(marks).save_png(check_dir.path_join("%s_head.png" % armor))
		Check.parts_sheet(parts, order).save_png(check_dir.path_join("%s_parts.png" % armor))
		Check.parts_detail(parts, order, res.ext_masks).save_png(check_dir.path_join("%s_detail.png" % armor))
		Check.owner_map(figure, res.owner, spec.joints).save_png(check_dir.path_join("%s_owner.png" % armor))
		# Authoring views (x4) of the upper and lower half.
		var half := h / 2 + 10
		Check.grid_view(figure, res.owner, spec, Rect2i(0, 0, w, half)).save_png(check_dir.path_join("%s_grid_a.png" % armor))
		Check.grid_view(figure, res.owner, spec, Rect2i(0, h - half, w, half)).save_png(check_dir.path_join("%s_grid_b.png" % armor))
		var poses := []
		var q := deg_to_rad(25.0)
		var turns := [{"arm": q, "leg": q, "swing": 0.6}, {"arm": -q, "leg": -q, "swing": -0.25},
				{"elbow": q, "knee": q, "swing": 1.2}, {"elbow": -q, "knee": -q, "swing": 1.9}]
		for turn in [{}] + turns:
			poses.append(Check.posed(parts, order, spec, turn, Color(0.2, 0.85, 0.3)))
		Check.row(poses).save_png(check_dir.path_join("%s_pose.png" % armor))
		# Each turned pose x2, cut to the figure (for looking at the joints).
		for i in turns.size():
			var img: Image = poses[i + 1]
			var box := Check.content_box(img, Color(0.2, 0.85, 0.3)).grow(8).intersection(Rect2i(Vector2i.ZERO, img.get_size()))
			Check.zoom(img.get_region(box), 2).save_png(check_dir.path_join("%s_pose%d.png" % [armor, i + 1]))
		Check.over(figure, Color(1, 0, 1)).save_png(check_dir.path_join("%s_figure.png" % armor))


## The art JSON (D4 format; coordinates in canvas pixels, `density` of them per world unit).
func _json(spec: Dictionary, order: Array, w: int, h: int) -> Dictionary:
	var acc := {}
	# Accessories in drawing order, so key order = order inside a layer.
	for name in order:
		if not spec.get("accessories", {}).has(name):
			continue
		var a: Dictionary = spec.accessories[name]
		var o := {}
		for k in ["layer", "attach", "hinge", "move", "amount", "scale", "behind"]:
			if a.has(k):
				o[k] = a[k]
		acc[name] = o
	var out := {
		"density": spec.density,
		"canvas": [w, h],
		"ground": spec.ground,
		"joints": spec.joints,
		"parts": order,
		"accessories": acc,
	}
	if spec.has("rigid"):
		out["rigid"] = spec.rigid
	if spec.has("muzzle"):
		out["muzzle"] = spec.muzzle
	out["head_at"] = spec.head_at
	out["head_box"] = spec.head_box
	out["source"] = {"panel": spec.panel, "from_2x": spec.get("from_2x", {})}
	return out
