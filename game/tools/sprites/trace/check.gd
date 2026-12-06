extends RefCounted
## Look-dev renders of a cut figure (phase 17 tracer): the composite, every part on a
## checkerboard, the ownership map, and the pose test that turns limbs about their
## joints and accessories about their hinges to show holes.

const Cutout = preload("res://tools/sprites/cutout.gd")

const TINTS := [Color("e6194b"), Color("3cb44b"), Color("ffe119"), Color("4363d8"), Color("f58231"), Color("911eb4"),
		Color("42d4f4"), Color("f032e6"), Color("bfef45"), Color("fabed4"), Color("469990"), Color("dcbeff"),
		Color("9a6324"), Color("800000"), Color("aaffc3"), Color("808000")]


## All parts blended back to front.
static func composite(parts: Dictionary, order: Array) -> Image:
	var first: Image = parts[order[0]]
	var out := Image.create(first.get_width(), first.get_height(), false, Image.FORMAT_RGBA8)
	out.fill(Color(0, 0, 0, 0))
	for name in order:
		var img: Image = parts[name]
		out.blend_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), Vector2i.ZERO)
	return out


static func checker(w: int, h: int, cell := 8) -> Image:
	var out := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in h:
		for x in w:
			out.set_pixel(x, y, Color(0.8, 0.8, 0.8) if ((x / cell + y / cell) % 2 == 0) else Color(0.62, 0.62, 0.62))
	return out


static func over(img: Image, bg: Color) -> Image:
	var out := Image.create(img.get_width(), img.get_height(), false, Image.FORMAT_RGBA8)
	out.fill(bg)
	out.blend_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), Vector2i.ZERO)
	return out


## Images side by side with a 4 px gap.
static func row(images: Array, bg := Color(0.3, 0.3, 0.3)) -> Image:
	var w := 0
	var h := 0
	for img in images:
		w += img.get_width() + 4
		h = maxi(h, img.get_height())
	var out := Image.create(maxi(w - 4, 1), h, false, Image.FORMAT_RGBA8)
	out.fill(bg)
	var x := 0
	for img in images:
		out.blit_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), Vector2i(x, 0))
		x += img.get_width() + 4
	return out


## The upper body x `factor` with the removed head's box (red), head_at (green) and
## the neck joint (yellow) drawn in.
static func head_marks(img: Image, spec: Dictionary, factor: int) -> Image:
	var hb: Array = spec.head_box
	var top := maxi(int(hb[1]) - 30, 0)
	var bottom := mini(int(hb[1] + hb[3]) + 50, img.get_height())
	var out := zoom(img.get_region(Rect2i(0, top, img.get_width(), bottom - top)), factor)
	var o := Vector2(0, top)
	var a := (Vector2(hb[0], hb[1]) - o) * factor
	var b := (Vector2(hb[0] + hb[2], hb[1] + hb[3]) - o) * factor
	for c in [[a, Vector2(b.x, a.y)], [Vector2(b.x, a.y), b], [b, Vector2(a.x, b.y)], [Vector2(a.x, b.y), a]]:
		_line(out, c[0], c[1], Color(1, 0, 0))
	var ha := (Vector2(spec.head_at[0], spec.head_at[1]) - o) * factor
	_line(out, ha - Vector2(8, 0), ha + Vector2(8, 0), Color(0, 1, 0))
	_line(out, ha - Vector2(0, 8), ha + Vector2(0, 8), Color(0, 1, 0))
	_dot(out, (Vector2(spec.joints.neck[0], spec.joints.neck[1]) - o) * factor, 2, Color(1, 1, 0))
	return out


## Bounding box of the pixels that are not the flat backdrop `bg`.
static func content_box(img: Image, bg: Color) -> Rect2i:
	var box := Rect2i()
	var found := false
	for y in img.get_height():
		for x in img.get_width():
			var c := img.get_pixel(x, y)
			if absf(c.r - bg.r) + absf(c.g - bg.g) + absf(c.b - bg.b) > 0.02:
				box = box.expand(Vector2i(x, y)) if found else Rect2i(x, y, 1, 1)
				found = true
	return box


static func zoom(img: Image, factor: int) -> Image:
	var out: Image = img.duplicate()
	out.resize(img.get_width() * factor, img.get_height() * factor, Image.INTERPOLATE_NEAREST)
	return out


## The figure over the sheet's background colour next to the sheet panel and their
## difference (x8, white = 32 / 255 or more).
static func match_sheet(panel: Image, figure: Image, bg: Color) -> Image:
	var mine := over(figure, bg)
	var diff := Image.create(panel.get_width(), panel.get_height(), false, Image.FORMAT_RGBA8)
	for y in panel.get_height():
		for x in panel.get_width():
			var a := panel.get_pixel(x, y)
			var b := mine.get_pixel(x, y)
			var d := maxf(maxf(absf(a.r - b.r), absf(a.g - b.g)), absf(a.b - b.b)) * 8.0
			diff.set_pixel(x, y, Color(d, d, d))
	return row([panel, mine, diff])


## The sheet panel next to the composite over a light grey and over magenta, and over
## white with the enclosed see-through pixels (enclosed()) in red: what the sheet's
## navy hides (a body part made transparent) shows on these backdrops.
static func vs_sheet(panel: Image, comp: Image, from_y: int) -> Image:
	var marked := over(comp, Color(1, 1, 1))
	var mask := enclosed(comp, from_y)
	for y in comp.get_height():
		for x in comp.get_width():
			if mask[y * comp.get_width() + x] != 0:
				marked.set_pixel(x, y, Color(1, 0, 0))
	return row([panel, over(comp, Color(0.8, 0.82, 0.85)), over(comp, Color(1, 0, 1)), marked])


## Pixels below row `from_y` that are mostly see-through (alpha < 0.5) while all eight
## rays from them meet a solid pixel (alpha >= 0.9) within `reach` px: holes in the
## body, or real gaps (between an arm and the body, between the legs), which the sheet
## must show as background too.
static func enclosed(img: Image, from_y: int, reach := 30) -> PackedByteArray:
	var w := img.get_width()
	var h := img.get_height()
	var px := img.get_data()
	var out := PackedByteArray()
	out.resize(w * h)
	out.fill(0)
	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, 1),
			Vector2i(1, -1), Vector2i(-1, -1)]
	for y in range(maxi(from_y, 0), h):
		for x in w:
			if px[(y * w + x) * 4 + 3] >= 128:
				continue
			var shut := true
			for d in dirs:
				var hit := false
				for k in range(1, reach + 1):
					var qx: int = x + d.x * k
					var qy: int = y + d.y * k
					if qx < 0 or qy < 0 or qx >= w or qy >= h:
						break
					if px[(qy * w + qx) * 4 + 3] >= 230:
						hit = true
						break
				if not hit:
					shut = false
					break
			if shut:
				out[y * w + x] = 1
	return out


## Every part on its own checkerboard, `cols` per row, a coloured bar above each
## (the same colour as in owner_map()).
static func parts_sheet(parts: Dictionary, order: Array, cols := 6) -> Image:
	var first: Image = parts[order[0]]
	var w := first.get_width()
	var h := first.get_height()
	var rows := int(ceil(order.size() / float(cols)))
	var out := Image.create((w + 4) * cols, (h + 10) * rows, false, Image.FORMAT_RGBA8)
	out.fill(Color(0.3, 0.3, 0.3))
	var board := checker(w, h)
	for i in order.size():
		var at := Vector2i((i % cols) * (w + 4), (i / cols) * (h + 10) + 6)
		out.blit_rect(board, Rect2i(0, 0, w, h), at)
		out.blend_rect(parts[order[i]], Rect2i(0, 0, w, h), at)
		out.fill_rect(Rect2i(at.x, at.y - 6, w, 5), TINTS[i % TINTS.size()])
	return out


## Every part cut to its used box, plain and with its extension tinted magenta, on a
## checkerboard, packed in rows at most `max_w` px wide (x `factor`).
static func parts_detail(parts: Dictionary, order: Array, ext_masks: Dictionary, factor := 2, max_w := 1600) -> Image:
	var tiles := []
	for i in order.size():
		var name: String = order[i]
		var img: Image = parts[name]
		var used := img.get_used_rect()
		if used.size.x == 0:
			continue
		used = used.grow(3).intersection(Rect2i(Vector2i.ZERO, img.get_size()))
		var plain := checker(used.size.x, used.size.y, 6)
		plain.blend_rect(img, used, Vector2i.ZERO)
		var tinted: Image = plain.duplicate()
		var mask: PackedByteArray = ext_masks.get(name, PackedByteArray())
		if not mask.is_empty():
			var w := img.get_width()
			for y in used.size.y:
				for x in used.size.x:
					if mask[(used.position.y + y) * w + used.position.x + x] != 0:
						tinted.set_pixel(x, y, tinted.get_pixel(x, y).lerp(Color(1, 0, 1), 0.55))
		var pair := row([plain, tinted], Color(0.15, 0.15, 0.15))
		var tile := Image.create(pair.get_width(), pair.get_height() + 6, false, Image.FORMAT_RGBA8)
		tile.fill(TINTS[i % TINTS.size()])
		tile.blit_rect(pair, Rect2i(Vector2i.ZERO, pair.get_size()), Vector2i(0, 6))
		tiles.append(zoom(tile, factor))
	# Pack the tiles in rows.
	var rows := [[]]
	var x := 0
	for t in tiles:
		if x > 0 and x + t.get_width() > max_w:
			rows.append([])
			x = 0
		rows[-1].append(t)
		x += t.get_width() + 4
	var images := []
	for r in rows:
		images.append(row(r))
	var w := 0
	var h := 0
	for img in images:
		w = maxi(w, img.get_width())
		h += img.get_height() + 4
	var out := Image.create(w, h, false, Image.FORMAT_RGBA8)
	out.fill(Color(0.3, 0.3, 0.3))
	var y := 0
	for img in images:
		out.blit_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), Vector2i(0, y))
		y += img.get_height() + 4
	return out


## The figure tinted by owner, with the bones and joints drawn in.
static func owner_map(figure: Image, owner: PackedInt32Array, joints: Dictionary, factor := 3) -> Image:
	var w := figure.get_width()
	var h := figure.get_height()
	var out := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in h:
		for x in w:
			var c := figure.get_pixel(x, y)
			var o := owner[y * w + x]
			if o < 0:
				out.set_pixel(x, y, Color(0.1, 0.1, 0.1))
			else:
				var g := c.get_luminance()
				out.set_pixel(x, y, Color(g, g, g).lerp(TINTS[o % TINTS.size()], 0.55))
	out.resize(w * factor, h * factor, Image.INTERPOLATE_NEAREST)
	for def in Cutout.PARTS:
		var a := Vector2(joints[def[1]][0], joints[def[1]][1]) * factor
		var b := Vector2(joints[def[2]][0], joints[def[2]][1]) * factor
		var steps := int(a.distance_to(b)) + 1
		for s in steps + 1:
			var p := a.lerp(b, s / float(steps))
			_dot(out, p, 0, Color(1, 1, 1))
	for k in joints:
		_dot(out, Vector2(joints[k][0], joints[k][1]) * factor, 2, Color(1, 0, 0) if k.begins_with("n_") else Color(0, 1, 1))
	return out


const NUMERALS := {
	"0": ["###", "#.#", "#.#", "#.#", "###"], "1": [".#.", "##.", ".#.", ".#.", "###"],
	"2": ["###", "..#", "###", "#..", "###"], "3": ["###", "..#", "###", "..#", "###"],
	"4": ["#.#", "#.#", "###", "..#", "..#"], "5": ["###", "#..", "###", "..#", "###"],
	"6": ["###", "#..", "###", "#.#", "###"], "7": ["###", "..#", "..#", "..#", "..#"],
	"8": ["###", "#.#", "###", "#.#", "###"], "9": ["###", "#.#", "###", "..#", "###"],
}


## Authoring view: `rect` of the figure over grey, enlarged `factor` times, with a grid
## every 10 canvas px (labelled every 50), part borders (white), bones and joints
## (near side red, far side cyan, others yellow), accessory hinges (magenta) and the
## spec's outlines (orange) and seeds (green).
static func grid_view(figure: Image, owner: PackedInt32Array, spec: Dictionary, rect: Rect2i, factor := 4) -> Image:
	var w := figure.get_width()
	var out := over(figure, Color(0.45, 0.45, 0.45))
	# Owners as a light tint.
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			var o := owner[y * w + x]
			if o >= 0 and figure.get_pixel(x, y).a > 0.0:
				out.set_pixel(x, y, out.get_pixel(x, y).lerp(TINTS[o % TINTS.size()], 0.3))
	out = out.get_region(rect)
	out.resize(rect.size.x * factor, rect.size.y * factor, Image.INTERPOLATE_NEAREST)
	var org := Vector2(rect.position)
	# Part borders: a line on the right / lower edge of a pixel whose neighbour has another owner.
	for y in range(rect.position.y, rect.end.y - 1):
		for x in range(rect.position.x, rect.end.x - 1):
			var o := owner[y * w + x]
			var px := (x - rect.position.x) * factor
			var py := (y - rect.position.y) * factor
			if owner[y * w + x + 1] != o and o >= 0 and owner[y * w + x + 1] >= 0:
				for k in factor:
					out.set_pixel(px + factor - 1, py + k, Color(1, 1, 1))
			if owner[(y + 1) * w + x] != o and o >= 0 and owner[(y + 1) * w + x] >= 0:
				for k in factor:
					out.set_pixel(px + k, py + factor - 1, Color(1, 1, 1))
	var gx := int(ceil(rect.position.x / 10.0)) * 10
	while gx < rect.end.x:
		var px := (gx - rect.position.x) * factor
		for y in out.get_height():
			if gx % 50 == 0 or y % 4 == 0:
				out.set_pixel(px, y, Color(1, 1, 0) if gx % 50 == 0 else Color(0.85, 0.85, 0.85))
		gx += 10
	var gy := int(ceil(rect.position.y / 10.0)) * 10
	while gy < rect.end.y:
		var py := (gy - rect.position.y) * factor
		for x in out.get_width():
			if gy % 50 == 0 or x % 4 == 0:
				out.set_pixel(x, py, Color(1, 1, 0) if gy % 50 == 0 else Color(0.85, 0.85, 0.85))
		gy += 10
	for entry in spec.get("outlines", []):
		var pts: Array = entry[1]
		for k in pts.size():
			_line(out, (Vector2(pts[k][0], pts[k][1]) - org) * factor,
					(Vector2(pts[(k + 1) % pts.size()][0], pts[(k + 1) % pts.size()][1]) - org) * factor, Color(1, 0.55, 0))
	for def in Cutout.PARTS:
		_line(out, (Vector2(spec.joints[def[1]][0], spec.joints[def[1]][1]) - org) * factor,
				(Vector2(spec.joints[def[2]][0], spec.joints[def[2]][1]) - org) * factor, Color(1, 1, 1))
	for k in spec.joints:
		var col := Color(1, 0, 0) if k.begins_with("n_") else (Color(0, 1, 1) if k.begins_with("f_") else Color(1, 1, 0))
		_dot(out, (Vector2(spec.joints[k][0], spec.joints[k][1]) - org) * factor, 2, col)
	for entry in spec.get("seeds", []):
		var pts: Array = entry[1] if typeof(entry[1][0]) == TYPE_ARRAY else [entry[1]]
		for k in pts.size():
			_dot(out, (Vector2(pts[k][0], pts[k][1]) - org) * factor, 2, Color(0, 1, 0))
			if k > 0:
				_line(out, (Vector2(pts[k - 1][0], pts[k - 1][1]) - org) * factor,
						(Vector2(pts[k][0], pts[k][1]) - org) * factor, Color(0, 1, 0))
	for name in spec.get("accessories", {}):
		var hinge: Array = spec.accessories[name].hinge
		_dot(out, (Vector2(hinge[0], hinge[1]) - org) * factor, 3, Color(1, 0, 1))
	gx = int(ceil(rect.position.x / 50.0)) * 50
	while gx < rect.end.x:
		_text(out, (gx - rect.position.x) * factor + 2, 2, str(gx))
		gx += 50
	gy = int(ceil(rect.position.y / 50.0)) * 50
	while gy < rect.end.y:
		_text(out, 2, (gy - rect.position.y) * factor + 2, str(gy))
		gy += 50
	return out


static func _text(img: Image, x: int, y: int, txt: String) -> void:
	for ci in txt.length():
		var glyph: Array = NUMERALS.get(txt[ci], [])
		for ry in glyph.size():
			for rx in 3:
				for sy in 2:
					for sx in 2:
						var px := x + ci * 8 + rx * 2 + sx
						var py := y + ry * 2 + sy
						if px >= 0 and py >= 0 and px < img.get_width() and py < img.get_height():
							img.set_pixel(px, py, Color(1, 1, 0) if glyph[ry][rx] == "#" else Color(0, 0, 0))


static func _line(img: Image, a: Vector2, b: Vector2, col: Color) -> void:
	var steps := int(a.distance_to(b)) + 1
	for s in steps + 1:
		_dot(img, a.lerp(b, s / float(steps)), 0, col)


static func _dot(img: Image, p: Vector2, r: int, col: Color) -> void:
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var x := int(p.x) + dx
			var y := int(p.y) + dy
			if x >= 0 and y >= 0 and x < img.get_width() and y < img.get_height():
				img.set_pixel(x, y, col)


## Pose test. `turn` (radians): "arm" / "elbow" / "leg" / "knee" turn both sides'
## limbs (near side +, far side -, so they spread), "swing" multiplies each
## accessory's `amount` (cape / coat / wings about their hinges), "scaled" applies each
## accessory's `scale` about its hinge (the rig does in every frame), and "crouch"
## ({"drop": px, "lean": radians}) lowers the pelvis and leans the torso with
## everything on it while the feet stay planted (two-bone legs, knees forward), as the
## rig's crouch does; a red line then marks the floor (ground + half a world unit,
## where the soles end). Accessories without a `move` and rigid parts stay with the
## torso. Parts are placed like the rig places them (rotation about the pivot joint,
## children follow) and sampled bilinearly. `stats`, if given, gets {"below": {part:
## px}}: opaque pixels of parts other than the boots below that floor line.
static func posed(parts: Dictionary, order: Array, spec: Dictionary, turn: Dictionary, bg: Color, margin := 40,
		stats := {}) -> Image:
	var first: Image = parts[order[0]]
	var w := first.get_width() + margin * 2
	var h := first.get_height() + margin * 2
	var joints := {}
	for k in spec.joints:
		joints[k] = Vector2(spec.joints[k][0], spec.joints[k][1])
	var rigid: Array = spec.get("rigid", [])
	var acc: Dictionary = spec.get("accessories", {})
	# Source -> posed transform per part.
	var body := Transform2D.IDENTITY
	var crouch: Dictionary = turn.get("crouch", {})
	if not crouch.is_empty():
		body = Transform2D(0.0, Vector2(0, float(crouch.drop))) * _about(joints.pelvis, float(crouch.lean))
	var xf := {"torso": body, "head": body}
	for side in ["n", "f"]:
		var sign := 1.0 if side == "n" else -1.0
		var upper := body * _about(joints[side + "_shoulder"], sign * float(turn.get("arm", 0.0)))
		xf[side + "_upper"] = upper
		xf[side + "_fore"] = upper * _about(joints[side + "_elbow"], sign * float(turn.get("elbow", 0.0)))
		var hip: Vector2 = joints[side + "_hip"]
		var knee: Vector2 = joints[side + "_knee"]
		var ankle: Vector2 = joints[side + "_ankle"]
		if crouch.is_empty():
			var thigh := _about(hip, sign * float(turn.get("leg", 0.0)))
			xf[side + "_thigh"] = thigh
			xf[side + "_boot"] = thigh * _about(knee, sign * float(turn.get("knee", 0.0)))
		else:
			# Two-bone leg from the lowered hip to the planted ankle, knee forward (+x).
			var hip2: Vector2 = body * hip
			var a := hip.distance_to(knee)
			var b := knee.distance_to(ankle)
			var d := clampf(hip2.distance_to(ankle), absf(a - b) + 0.01, a + b - 0.01)
			var along := (a * a - b * b + d * d) / (2.0 * d)
			var dir := (ankle - hip2).normalized()
			var side_dir := Vector2(-dir.y, dir.x)
			if side_dir.x < 0.0:
				side_dir = -side_dir
			var knee2 := hip2 + dir * along + side_dir * sqrt(maxf(a * a - along * along, 0.0))
			xf[side + "_thigh"] = _bone_xf(hip, knee, hip2, knee2)
			xf[side + "_boot"] = _bone_xf(knee, ankle, knee2, ankle)
	for name in rigid:
		xf[name] = body
	for name in acc:
		var a: Dictionary = acc[name]
		var base: Transform2D = xf.get(a.attach, Transform2D.IDENTITY)
		var hinge := Vector2(a.hinge[0], a.hinge[1])
		var swing := 0.0
		if a.get("move", "") != "":
			swing = float(a.get("amount", 0.0)) * float(turn.get("swing", 0.0))
		var local := _about(hinge, swing)
		var sc := float(a.get("scale", 1.0)) if turn.get("scaled", false) else 1.0
		if sc != 1.0:
			local = local * Transform2D(0.0, hinge) * Transform2D(Vector2(sc, 0), Vector2(0, sc), Vector2.ZERO) * Transform2D(0.0, -hinge)
		xf[name] = base * local
	var acc_r := PackedFloat32Array()
	acc_r.resize(w * h * 4)
	for i in w * h:
		acc_r[i * 4] = bg.r
		acc_r[i * 4 + 1] = bg.g
		acc_r[i * 4 + 2] = bg.b
		acc_r[i * 4 + 3] = 1.0
	# The floor: where the soles end (ground + half a world unit), on the posed canvas.
	var floor_y := INF
	if not crouch.is_empty():
		floor_y = float(spec.ground) + 0.5 * float(spec.density) + margin
	var below := {}
	for name in order:
		var img: Image = parts[name]
		var used := img.get_used_rect()
		if used.size.x == 0:
			continue
		var count_below: bool = not name.ends_with("_boot")
		var t: Transform2D = Transform2D(0.0, Vector2(margin, margin)) * (xf.get(name, Transform2D.IDENTITY) as Transform2D)
		var inv := t.affine_inverse()
		var box := Rect2(t * Vector2(used.position), Vector2.ZERO)
		for corner in [Vector2(used.end.x, used.position.y), Vector2(used.position.x, used.end.y), Vector2(used.end)]:
			box = box.expand(t * corner)
		var x0 := maxi(int(floor(box.position.x)) - 1, 0)
		var y0 := maxi(int(floor(box.position.y)) - 1, 0)
		var x1 := mini(int(ceil(box.end.x)) + 1, w - 1)
		var y1 := mini(int(ceil(box.end.y)) + 1, h - 1)
		var iw := img.get_width()
		var ih := img.get_height()
		var px := img.get_data()
		for y in range(y0, y1 + 1):
			for x in range(x0, x1 + 1):
				var s: Vector2 = inv * Vector2(x + 0.5, y + 0.5) - Vector2(0.5, 0.5)
				var sx := int(floor(s.x))
				var sy := int(floor(s.y))
				if sx < -1 or sy < -1 or sx >= iw or sy >= ih:
					continue
				var fx := s.x - sx
				var fy := s.y - sy
				var r := 0.0
				var g := 0.0
				var b := 0.0
				var a := 0.0
				for k in 4:
					var qx := sx + (k & 1)
					var qy := sy + (k >> 1)
					if qx < 0 or qy < 0 or qx >= iw or qy >= ih:
						continue
					var wgt := (fx if (k & 1) == 1 else 1.0 - fx) * (fy if (k >> 1) == 1 else 1.0 - fy)
					var q := (qy * iw + qx) * 4
					var qa := px[q + 3] / 255.0 * wgt
					r += px[q] / 255.0 * qa
					g += px[q + 1] / 255.0 * qa
					b += px[q + 2] / 255.0 * qa
					a += qa
				if a <= 0.0:
					continue
				if count_below and a >= 0.5 and y + 0.5 > floor_y:
					below[name] = below.get(name, 0) + 1
				var d := (y * w + x) * 4
				acc_r[d] = acc_r[d] * (1.0 - a) + r
				acc_r[d + 1] = acc_r[d + 1] * (1.0 - a) + g
				acc_r[d + 2] = acc_r[d + 2] * (1.0 - a) + b
	var out := PackedByteArray()
	out.resize(w * h * 4)
	for i in w * h:
		out[i * 4] = int(clampf(acc_r[i * 4], 0.0, 1.0) * 255.0)
		out[i * 4 + 1] = int(clampf(acc_r[i * 4 + 1], 0.0, 1.0) * 255.0)
		out[i * 4 + 2] = int(clampf(acc_r[i * 4 + 2], 0.0, 1.0) * 255.0)
		out[i * 4 + 3] = 255
	stats["below"] = below
	var img := Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, out)
	if floor_y < h:
		img.fill_rect(Rect2i(0, int(floor_y), w, 1), Color(1, 0, 0))
	return img


## Rotation by `angle` about the point `p`.
static func _about(p: Vector2, angle: float) -> Transform2D:
	return Transform2D(angle, p) * Transform2D(0.0, -p)


## The rigid motion that puts the bone a -> b on a2 -> b2 (turned about a, moved; never
## stretched).
static func _bone_xf(a: Vector2, b: Vector2, a2: Vector2, b2: Vector2) -> Transform2D:
	var rot := (b2 - a2).angle() - (b - a).angle()
	return Transform2D(0.0, a2) * Transform2D(rot, Vector2.ZERO) * Transform2D(0.0, -a)
