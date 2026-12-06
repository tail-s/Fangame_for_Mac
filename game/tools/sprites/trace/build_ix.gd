extends SceneTree
## Builds IX's part-by-part art at the design sheet's native size (phase 17, D5):
##   godot --headless --path game -s res://tools/sprites/trace/build_ix.gd -- \
##       --sheet=/abs/sheet6.png [--armor=brave] [--check=/abs/dir] [--dry]
## The sheet (the user's six-armor design sheet, 1746 x 1084) stays outside the repo.
## Per armor (ix_spec.gd): the figure is lifted off its panel (extract.gd), cut into
## the rig's parts and every part extended under the parts in front of it (cut.gd).
## The sheet's head is dropped: IX's own head (tools/sprites/figures/ix_head.gd, sized
## and placed from head_box / head_at) is drawn on the head part, and the bodysuit neck
## it turns on is drawn into the torso behind its collar. Then everything is written to
## res://tools/sprites/art/ in the D4 art format:
##   ix_<armor>_parts.png  every part on its own full canvas, side by side ("parts" order)
##   ix_<armor>.png        all parts composited (look-dev)
##   ix_<armor>.json       density, canvas, ground, joints, parts (back to front),
##                         accessories, rigid, muzzle, head_at, head_box (see ix_spec.gd),
##                         head_cut ([x, y, w, h] of everything removed with the sheet's
##                         head, fins and crest included: what IX's own head must cover
##                         on the body; regrown wings have no hole there),
##                         source (panel and registration, for reference)
## Printed per armor (on the body before the head is drawn): pixels that differ between
## the parts' composite and the figure,
## figure pixels no part holds and part pixels outside the figure (all must be 0: the
## cut against the extraction, NOT against the sheet; counted apart: soft front edges
## over a regrown part, outline pixels regrown over and the removed head's area regrown
## behind it), the background pieces the figure encloses (filled = given back to the
## body as its own dark paint) and, with --check, the opaque pixels below the floor in
## the crouch pose (boots excepted; an approximation: the rig's crouch kneels on the
## far knee, this one keeps both feet planted).
## --check also writes look-dev renders (with IX's head unless named headless):
## <armor>_face.png (the sheet's head | IX's head on the body, x6, the sheet head's box
## in red: sizes and places compared at one scale), <armor>_vs.png (sheet | the body over
## light grey | over magenta | over white with enclosed see-through pixels red, x2: the
## one that shows a body part the extraction lost; the count is printed),
## _match.png (sheet | figure over the sheet's navy | difference, x2: the navy hides
## lost dark paint, use _vs for that), _light.png (the headless body over a light backdrop,
## x2), _head.png (the removed head's box, head_at and the neck joint, x3), _parts.png
## (every part on a checkerboard), _detail.png (every part cut out, plain and with its
## extension tinted), _owner.png (who owns what, bones and joints, x3), _grid_a /
## _grid_b.png (upper / lower half x4 with a labelled grid, part borders, joints,
## outlines: for placing points by eye), _pose.png and _pose1.._pose8.png (as the rig
## shows the figure, accessories scaled about their hinges: at rest, limbs turned +-25
## degrees about their joints and accessories about their hinges, the weapon arm held
## forward, a stride, the crouch with a red floor line; on a bright backdrop, each also
## cut out x2) and _figure.png (the extraction over magenta).
## --dry skips writing the art files.

const Extract = preload("res://tools/sprites/trace/extract.gd")
const Cut = preload("res://tools/sprites/trace/cut.gd")
const Check = preload("res://tools/sprites/trace/check.gd")
const Spec = preload("res://tools/sprites/trace/ix_spec.gd")
const IxHead = preload("res://tools/sprites/figures/ix_head.gd")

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
	var mixed := 0
	var repainted := 0
	var owned := 0
	var removed := 0
	var lost := 0
	var spill := 0
	var regrown_head := 0
	var head_cut := Rect2i()
	for y in h:
		for x in w:
			var o: int = res.owner[y * w + x]
			var a := comp.get_pixel(x, y)
			var b := figure.get_pixel(x, y)
			if o == head or o < 0:
				if o == head:
					removed += 1
					head_cut = head_cut.expand(Vector2i(x, y)) if removed > 1 else Rect2i(x, y, 0, 0)
				elif b.a > 0.0:
					lost += 1
				# (A part allowed into the removed head by `head_reach` may show there, and
				# so may a part regrown behind it: wings.)
				if a.a > 0.0 and o < 0:
					spill += 1
				elif a.a > 0.0:
					var behind_head := false
					for name in order:
						var m: PackedByteArray = res.ext_masks[name]
						if not m.is_empty() and m[y * w + x] != 0:
							behind_head = true
							break
					if behind_head:
						regrown_head += 1
					elif (spec.get("head_reach", {}) as Dictionary).is_empty():
						spill += 1
			else:
				owned += 1
				# (Blending a soft edge pixel onto nothing may round by one level.)
				if maxf(maxf(absf(a.r - b.r), absf(a.g - b.g)), maxf(absf(a.b - b.b), absf(a.a - b.a))) > 1.5 / 255.0:
					# A soft front edge over a part regrown behind it shows that part
					# through (as the sheet showed the glow behind the body): counted apart.
					var under := false
					var own_mask: PackedByteArray = res.ext_masks[order[o]]
					if not own_mask.is_empty() and own_mask[y * w + x] != 0:
						# The body's or the sheet head's outline lying on a regrown part,
						# regrown over (cut.gd _regrow "absorb").
						repainted += 1
						continue
					if b.a < 1.0:
						for k in o:
							var m: PackedByteArray = res.ext_masks[order[k]]
							if not m.is_empty() and m[y * w + x] != 0:
								under = true
								break
					if under:
						mixed += 1
					else:
						wrong += 1
	# IX's own head on the head part; the neck it turns on behind the torso's collar (so
	# a turned head shows the neck, never a gap).
	var hb: Array = spec.head_box
	var drawn := IxHead.render(armor, float(spec.density), Vector2i(w, h), Rect2(hb[0], hb[1], hb[2], hb[3]),
			Vector2(spec.head_at[0], spec.head_at[1]), res.outline)
	parts["head"] = drawn.head
	var torso: Image = drawn.neck
	torso.blend_rect(parts.torso, Rect2i(0, 0, w, h), Vector2i.ZERO)
	parts["torso"] = torso
	# Head pieces that move on their own (Ranger's antenna): accessories carried by the
	# head, drawn in front of it.
	if not drawn.extras.is_empty():
		spec = spec.duplicate(true)
	for piece in drawn.extras:
		order.insert(order.find("head") + 1, piece.name)
		parts[piece.name] = piece.img
		res.extended[piece.name] = 0
		res.ext_masks[piece.name] = PackedByteArray()
		spec.accessories[piece.name] = piece.accessory
	var headless := comp
	comp = Check.composite(parts, order)
	var sizes := []
	for name in order:
		var used: Rect2i = parts[name].get_used_rect()
		sizes.append("%s %dx%d+%d" % [name, used.size.x, used.size.y, res.extended[name]])
	head_cut.size += Vector2i.ONE
	print("%s: canvas %dx%d, figure box %s, %d px in parts, %d px of head removed (box %s, %d regrown behind it), %d px differ from the figure (+%d soft front edges over a regrown part, %d outline px regrown over), %d lost, %d spilt, %d ms" % [
			armor, w, h, ex.rect, owned, removed, head_cut, regrown_head, wrong, mixed, repainted, lost, spill, Time.get_ticks_msec() - t0])
	print("   parts (used box + extension px): ", ", ".join(sizes))
	var hl := []
	for hole in ex.holes:
		var r: Rect2i = hole.rect
		hl.append("%d,%d %dx%d %dpx%s" % [r.position.x, r.position.y, r.size.x, r.size.y, hole.size, " filled" if hole.filled else ""])
	print("   enclosed background pieces: ", ", ".join(hl))
	if not dry:
		var dir := ProjectSettings.globalize_path(ART)
		var atlas := Image.create(w * order.size(), h, false, Image.FORMAT_RGBA8)
		atlas.fill(Color(0, 0, 0, 0))
		for i in order.size():
			atlas.blit_rect(parts[order[i]], Rect2i(0, 0, w, h), Vector2i(i * w, 0))
		atlas.save_png(dir.path_join("ix_%s_parts.png" % armor))
		comp.save_png(dir.path_join("ix_%s.png" % armor))
		var f := FileAccess.open(dir.path_join("ix_%s.json" % armor), FileAccess.WRITE)
		f.store_string(JSON.stringify(_json(spec, order, w, h, head_cut), " ", false) + "\n")
		f.close()
	if check_dir != "":
		var bg: Color = ex.bg
		# The sheet's head next to IX's at one scale, x6, the sheet head's box in red.
		var hbox := Rect2i(int(hb[0]), int(hb[1]), int(hb[2]), int(hb[3]))
		var around := hbox.grow_individual(28, 30, 22, 14).intersection(Rect2i(0, 0, w, h))
		var faces := []
		for img in [sheet.get_region(panel), Check.over(comp, bg)]:
			var big := Check.zoom((img as Image).get_region(around), 6)
			var a := Vector2(hbox.position - around.position) * 6.0
			var b := a + Vector2(hbox.size) * 6.0
			for c in [[a, Vector2(b.x, a.y)], [Vector2(b.x, a.y), b], [b, Vector2(a.x, b.y)], [Vector2(a.x, b.y), a]]:
				Check._line(big, c[0], c[1], Color(1, 0, 0))
			faces.append(big)
		Check.row(faces).save_png(check_dir.path_join("%s_face.png" % armor))
		Check.zoom(Check.match_sheet(sheet.get_region(panel), headless, bg), 2).save_png(check_dir.path_join("%s_match.png" % armor))
		# Against the sheet on backdrops that are not its navy (a body part the
		# extraction made see-through shows here, not in _match), x2.
		var from_y := int(spec.head_at[1]) + 4
		var shut := Check.enclosed(comp, from_y)
		var n_shut := 0
		for v in shut:
			n_shut += v
		print("   enclosed see-through px below the head: %d (gaps between limbs, or holes: see _vs.png)" % n_shut)
		Check.zoom(Check.vs_sheet(sheet.get_region(panel), comp, from_y), 2).save_png(check_dir.path_join("%s_vs.png" % armor))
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
		# Poses as the rig shows them: accessories scaled about their hinges (every
		# frame), limbs +-25 degrees, the weapon arm held forward, a stride, and the
		# crouch (pelvis 11 world units lower, torso leaning 0.42 rad, feet planted).
		var poses := []
		var q := deg_to_rad(25.0)
		var turns := [{"scaled": true}, {"arm": q, "leg": q, "swing": 0.6, "scaled": true},
				{"arm": -q, "leg": -q, "swing": -0.25, "scaled": true}, {"elbow": q, "knee": q, "swing": 1.2, "scaled": true},
				{"elbow": -q, "knee": -q, "swing": 1.9, "scaled": true}, {"arm": -1.4, "elbow": -0.3, "swing": 0.4, "scaled": true},
				{"arm": 0.9, "leg": 0.45, "knee": -0.5, "swing": 0.8, "scaled": true},
				{"crouch": {"drop": 11.0 * float(spec.density), "lean": 0.42}, "swing": 0.35, "scaled": true}]
		for turn in [{}] + turns:
			var stats := {}
			poses.append(Check.posed(parts, order, spec, turn, Color(0.2, 0.85, 0.3), 70, stats))
			if turn.has("crouch"):
				print("   crouch: opaque px below the floor (boots excepted): ", stats.below)
		Check.row(poses).save_png(check_dir.path_join("%s_pose.png" % armor))
		# Each turned pose x2, cut to the figure (for looking at the joints).
		for i in turns.size():
			var img: Image = poses[i + 1]
			var box := Check.content_box(img, Color(0.2, 0.85, 0.3)).grow(8).intersection(Rect2i(Vector2i.ZERO, img.get_size()))
			Check.zoom(img.get_region(box), 2).save_png(check_dir.path_join("%s_pose%d.png" % [armor, i + 1]))
		Check.over(figure, Color(1, 0, 1)).save_png(check_dir.path_join("%s_figure.png" % armor))


## The art JSON (D4 format; coordinates in canvas pixels, `density` of them per world unit).
## `head_cut`: box of every pixel removed with the sheet's head (fins and crest
## included, so larger than head_box): what IX's own head must cover.
func _json(spec: Dictionary, order: Array, w: int, h: int, head_cut: Rect2i) -> Dictionary:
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
	out["head_cut"] = [head_cut.position.x, head_cut.position.y, head_cut.size.x, head_cut.size.y]
	out["source"] = {"panel": spec.panel, "from_2x": spec.get("from_2x", {})}
	return out
