extends SceneTree
## IX's heads against the design sheet's, per armor, at sprite scale (the drawings are the
## sheet's figures at their native size, so canvas texels are sheet pixels):
##   godot --headless --path game -s res://tools/sprites/trace/heads.gd [-- --old] [-- --png=/abs/dir]
## For each armor: the sheet head's box (head_box in tools/sprites/art/ix_<armor>.json,
## measured on the sheet without fins) and the box of IX's own helmet drawn bare (no fins,
## horns, crown or antenna: IxHead.render(.., bare)), both as width, height and the box
## centre from the midpoint of the shoulders, in world units, with the differences.
## --old draws the helmet as it was placed before the fit (one scale from the box's area,
## no dome / back fit) for comparison. --png also writes <armor>_head.png: the sheet's
## head with its box (red) beside IX's head on the body with the drawn helmet's box
## (green), x4 (needs --sheet=/abs/sheet6.png).

const IxHead = preload("res://tools/sprites/figures/ix_head.gd")
const Spec = preload("res://tools/sprites/trace/ix_spec.gd")
const ART := "res://tools/sprites/art/"


func _init() -> void:
	var old := false
	var png := ""
	var sheet_path := ""
	for a in OS.get_cmdline_user_args():
		if a == "--old":
			old = true
		elif a.begins_with("--png="):
			png = a.substr(6)
		elif a.begins_with("--sheet="):
			sheet_path = a.substr(8)
	print("armor     sheet w x h (centre from shoulders)   drawn w x h (centre)            dw%    dh%   dcentre")
	for armor in Spec.ARMORS:
		var m := measure(armor, old)
		print("%-9s %5.2f x %5.2f (%+5.2f, %+6.2f)        %5.2f x %5.2f (%+5.2f, %+6.2f)      %+5.1f  %+5.1f  %.2f" % [armor,
				m.sheet.size.x, m.sheet.size.y, m.sheet_c.x, m.sheet_c.y, m.drawn.size.x, m.drawn.size.y, m.drawn_c.x,
				m.drawn_c.y, m.dw * 100.0, m.dh * 100.0, m.sheet_c.distance_to(m.drawn_c)])
		if png != "" and sheet_path != "":
			_png(armor, m, png, sheet_path)
	quit(0)


static func art(armor: String) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(ART + "ix_%s.json" % armor))


## {sheet: Rect2 (world units), drawn: Rect2, sheet_c / drawn_c: box centres from the
## shoulders' midpoint (world units), dw / dh: drawn / sheet - 1, box_px: the drawn box in
## canvas texels}.
static func measure(armor: String, old := false) -> Dictionary:
	var d := art(armor)
	var k := float(d.density)
	var hb: Array = d.head_box
	var sheet := Rect2(hb[0], hb[1], hb[2], hb[3])
	var img := bare(armor, old)
	var used := opaque_rect(img)
	var j: Dictionary = d.joints
	var mid := (Vector2(j.n_shoulder[0], j.n_shoulder[1]) + Vector2(j.f_shoulder[0], j.f_shoulder[1])) * 0.5
	var drawn := Rect2(used)
	return {"sheet": Rect2(sheet.position / k, sheet.size / k), "drawn": Rect2(drawn.position / k, drawn.size / k),
			"sheet_c": (sheet.get_center() - mid) / k, "drawn_c": (drawn.get_center() - mid) / k,
			"dw": drawn.size.x / sheet.size.x - 1.0, "dh": drawn.size.y / sheet.size.y - 1.0, "box_px": used,
			"sheet_px": sheet}


## IX's bare helmet for `armor` on the drawing's canvas (old: the placement before the fit).
static func bare(armor: String, old := false) -> Image:
	var d := art(armor)
	var hb: Array = d.head_box
	var box := Rect2(hb[0], hb[1], hb[2], hb[3])
	var at := Vector2(d.head_at[0], d.head_at[1])
	var size := Vector2i(int(d.canvas[0]), int(d.canvas[1]))
	if not old:
		return IxHead.render(armor, float(d.density), size, box, at, Color("070a1a"), true).head
	# Before the fit: one scale from the box's area, the chin on head_at, no warp.
	var unit := float(d.density) * 0.5
	var s_px := sqrt(box.size.x * box.size.y / (IxHead.HELMET_BOX.size.x * IxHead.HELMET_BOX.size.y))
	var o_px := at - IxHead.CHIN * s_px
	var lo := (o_px + Vector2(-17.0, -24.0) * s_px).floor()
	var hi := (o_px + Vector2(12.0, 12.0) * s_px).ceil()
	var span := Vector2i(int(hi.x - lo.x), int(hi.y - lo.y))
	var r := IxHead.HdRaster.new(span.x / unit, span.y / unit, unit)
	IxHead.draw(r, (o_px - lo) / unit, armor, s_px / unit, Vector2.ONE, true)
	r.finish(Color("070a1a"))
	var img := Image.create(size.x, size.y, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	img.blit_rect(r.img, Rect2i(Vector2i.ZERO, Vector2i(mini(r.w, span.x), mini(r.h, span.y))), Vector2i(lo))
	return img


## Box of the texels more than half covered.
static func opaque_rect(img: Image) -> Rect2i:
	var lo := Vector2i(1 << 20, 1 << 20)
	var hi := Vector2i(-1, -1)
	var used := img.get_used_rect()
	for y in range(used.position.y, used.end.y):
		for x in range(used.position.x, used.end.x):
			if img.get_pixel(x, y).a > 0.5:
				lo = Vector2i(mini(lo.x, x), mini(lo.y, y))
				hi = Vector2i(maxi(hi.x, x), maxi(hi.y, y))
	return Rect2i(lo, hi - lo + Vector2i.ONE) if hi.x >= 0 else Rect2i()


func _png(armor: String, m: Dictionary, dir: String, sheet_path: String) -> void:
	var d := art(armor)
	var sheet := Image.load_from_file(sheet_path)
	sheet.convert(Image.FORMAT_RGBA8)
	var pn: Array = Spec.FIGURES[armor].panel
	var comp := Image.load_from_file(ProjectSettings.globalize_path(ART + "ix_%s.png" % armor))
	comp.convert(Image.FORMAT_RGBA8)
	var sb: Rect2 = m.sheet_px
	var view := Rect2i(Vector2i(sb.position) - Vector2i(34, 34), Vector2i(sb.size) + Vector2i(68, 60))
	var a := sheet.get_region(Rect2i(view.position + Vector2i(pn[0], pn[1]), view.size))
	var b := Image.create(view.size.x, view.size.y, false, Image.FORMAT_RGBA8)
	b.fill(Color("1c2a48"))
	b.blend_rect(comp, view, Vector2i.ZERO)
	var z := 4
	var out := Image.create(view.size.x * 2 * z + 8, view.size.y * z, false, Image.FORMAT_RGBA8)
	out.fill(Color.BLACK)
	for pair in [[a, sb, Color.RED, 0], [b, Rect2(m.box_px), Color(0.2, 1, 0.3), view.size.x * z + 8]]:
		var im: Image = (pair[0] as Image).duplicate()
		im.resize(view.size.x * z, view.size.y * z, Image.INTERPOLATE_NEAREST)
		var box: Rect2 = pair[1]
		var r := Rect2i(Vector2i((box.position - Vector2(view.position)) * z), Vector2i(box.size * z))
		for t in 2:
			for x in range(r.position.x, r.end.x):
				im.set_pixel(x, r.position.y + t, pair[2])
				im.set_pixel(x, r.end.y - 1 - t, pair[2])
			for y in range(r.position.y, r.end.y):
				im.set_pixel(r.position.x + t, y, pair[2])
				im.set_pixel(r.end.x - 1 - t, y, pair[2])
		out.blit_rect(im, Rect2i(Vector2i.ZERO, im.get_size()), Vector2i(pair[3], 0))
	out.save_png(dir.path_join("%s_head.png" % armor))
