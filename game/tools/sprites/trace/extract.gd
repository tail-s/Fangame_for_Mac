extends RefCounted
## Figure extraction at native size (phase 17): lifts one painted figure off the armor
## design sheet. The sheet is a soft painting on a flat dark navy: the figures' outline
## is only a little darker than the background, a faint dark aura surrounds every
## figure and a soft shadow lies under the feet, so a plain colour key does not work.
##   1. "Background-like" pixels: within `bg_up` above and `bg_dn` below the background
##      colour in every channel (the aura counts as background; inside the ground shadow
##      zone, rows from `shadow_from`, every dark pixel does).
##   2. Background = the background-like pixels of blobs at least 2 * `open` px thick
##      (an opening: eroded, then grown back through background-like pixels only).
##      Thin dark lines inside the figure have such colours too, but they are thin.
##   3. Figure = the largest connected piece of the rest (neighbouring sprites, panel
##      lines and text drop out). Under the feet, where the shadow swallowed the
##      outline, `sole_line` px of dark pixels are put back.
##   4. Alpha: the figure is solid except for the rings of pixels next to the
##      background. A ring pixel is as opaque as it is outline-dark (and close to a
##      clear figure pixel: the aura darkens towards the figure and would leave
##      whiskers) or as it is brighter than the background; the next ring is only
##      looked at behind pixels that came out mostly transparent, so the peeling stops
##      at the outline. The painting's own soft edge into the dark stays: it is the
##      figure's outline. Inside a `soft` polygon (glowing wings) a pixel instead takes
##      the most transparent colour that explains it, up to `soft_reach` rings deep.
##      Colours are un-mixed from the background, so the figure over the sheet's navy
##      gives the sheet back and no navy halo shows on another backdrop.
## Background pieces the figure encloses (not on the panel's edge) of at most
## `hole_fill` px and outside the glow are given back to the figure before step 3: the
## body's darkest paint (the bodysuit between plates, a crotch, the inside of a fist)
## is as dark as the background. The big ones are real gaps (arm / body, legs); a small
## real gap is named by a point in `gaps`.
## The body in front of a glow must be fenced off with `hard` polygons: inside `soft`
## a dark bodysuit would be peeled as if it were glow. The background a glow lights up
## between such a polygon's edge and the body's outline is still peeled as glow,
## `hard_margin` px deep at most, until a sharp step down (the outline).
## Nothing here compares with the sheet: look at build_ix.gd's _vs.png (the result
## next to the sheet on backdrops that are not its navy).

const Grid = preload("res://tools/sprites/trace/grid.gd")

const DEFAULTS := {
	"bg_up": 5,          # background-like: at most this much above the background (0..255)
	"bg_dn": 13,         # ... and this much below it (covers the dark aura)
	"black_dn": 18,      # this much below it: outline black for certain
	"solid_up": 17,      # this much above it: solid for certain
	"shadow_from": -1,   # canvas row where the ground shadow may start (-1: none)
	"sole_line": 2.0,    # px of dark outline kept under the feet inside the shadow zone
	"open": 2.0,         # half thickness of the thinnest background blob
	"rings": 3,          # how many pixel rings the alpha pass may peel
	"speck": 150,        # biggest dark blob away from any colour that is dropped as aura
	"soft": [],          # polygons with glow: peeled up to `soft_reach` rings
	"hard": [],          # polygons taken out of `soft` again (the body in front of wings)
	"soft_reach": 14,
	"glow_step": 8,      # a pixel this much darker than the glow pixel before it is solid ...
	"glow_dark": 10,     # ... when it is at most this much above the background (an outline)
	"hard_margin": 0,    # px the glow peel may go on into a hard polygon (lit background) ...
	"edge_step": 16,     # ... until a pixel this much darker than the one before it (the body's edge)
	"edge_fade": 0,      # glow alpha fades to 0 over this many px at the panel's edge
	"dust": 3.0,         # faint pixels further than this from any half-solid one go (outside the glow)
	"hole_fill": 200,    # enclosed background pieces up to this size (px) are the body's paint
	"gaps": [],          # points in enclosed background pieces that are real gaps (never filled)
	"keep": [],          # polygons forced to be figure
	"drop": [],          # polygons forced to be background
}


## Returns {"img": the panel with the background removed (RGBA8, panel size),
## "rect": bounding box of the figure in the panel, "bg": background colour, "holes":
## the enclosed background pieces, [{"rect", "size", "filled", "at"}]}.
## Polygons are in panel pixels.
static func figure(sheet: Image, panel: Rect2i, options := {}) -> Dictionary:
	var o := DEFAULTS.duplicate()
	for k in options:
		o[k] = options[k]
	var src := sheet.get_region(panel)
	src.convert(Image.FORMAT_RGBA8)
	var w := src.get_width()
	var h := src.get_height()
	var n := w * h
	var px := src.get_data()
	var bg := _border_median(px, w, h)
	var br: int = bg[0]
	var bgc: int = bg[1]
	var bb: int = bg[2]
	var keep := _union(o.keep, w, h)
	var drop := _union(o.drop, w, h)
	var soft := _union(o.soft, w, h)
	var hard := _union(o.hard, w, h)
	for i in n:
		if hard[i] != 0:
			soft[i] = 0
	var shadow_from: int = o.shadow_from if int(o.shadow_from) >= 0 else h
	# 1. background-like pixels; how far above / below the background each pixel is.
	var up := PackedInt32Array()
	var dn := PackedInt32Array()
	up.resize(n)
	dn.resize(n)
	var like := PackedByteArray()
	like.resize(n)
	var unlike := PackedByteArray()
	unlike.resize(n)
	for i in n:
		var r := px[i * 4]
		var g := px[i * 4 + 1]
		var b := px[i * 4 + 2]
		var u := maxi(maxi(r - br, g - bgc), b - bb)
		var d := maxi(maxi(br - r, bgc - g), bb - b)
		up[i] = u
		dn[i] = d
		# The ground shadow is as dark as the outline: there every dark pixel is
		# background-like, and the outline under the feet is put back below.
		var is_like := drop[i] != 0 or (keep[i] == 0 and u <= int(o.bg_up) and (d <= int(o.bg_dn) or i / w >= shadow_from))
		like[i] = 1 if is_like else 0
		unlike[i] = 0 if is_like else 1
	# 2. opening: background-like pixels `open` px away from anything else, grown back
	# through background-like pixels.
	var depth_like := Grid.distance(Grid.nearest(unlike, w, h), w)
	var is_bg := PackedByteArray()
	is_bg.resize(n)
	var front := PackedInt32Array()
	for i in n:
		is_bg[i] = 1 if (drop[i] != 0 or (like[i] != 0 and depth_like[i] >= float(o.open))) else 0
		if is_bg[i] != 0:
			front.append(i)
	for step in int(ceil(float(o.open))) + 1:
		var grown := PackedInt32Array()
		for i in front:
			var x := i % w
			for q in [i - 1, i + 1, i - w, i + w, i - w - 1, i - w + 1, i + w - 1, i + w + 1]:
				if q < 0 or q >= n or absi(q % w - x) > 1:
					continue
				if is_bg[q] == 0 and like[q] != 0:
					is_bg[q] = 1
					grown.append(q)
		front = grown
	# Background pieces the figure encloses: the small ones away from any glow are the
	# body's own darkest paint (bodysuit, shading as dark as the navy), the big ones the
	# gaps between an arm and the body or between the legs.
	var holes := _holes(is_bg, drop, soft, int(o.hole_fill), o.gaps, w, h)
	var fig := PackedByteArray()
	fig.resize(n)
	for i in n:
		fig[i] = 1 - is_bg[i]
	# 3. largest connected piece.
	fig = _largest(fig, w, h)
	# The outline under the feet: dark pixels of the shadow zone right next to the figure.
	var sole := PackedFloat32Array()
	sole.resize(n)
	sole.fill(0.0)
	if shadow_from < h:
		var to_fig := Grid.distance(Grid.nearest(fig, w, h), w)
		for i in range(shadow_from * w, n):
			if fig[i] == 0 and drop[i] == 0 and up[i] <= int(o.bg_up) and to_fig[i] <= float(o.sole_line):
				var a := clampf((dn[i] - 8) / 8.0, 0.0, 1.0)
				if to_fig[i] > 1.0:
					a *= clampf(float(o.sole_line) + 0.5 - to_fig[i], 0.0, 1.0)
				sole[i] = a
		for i in range(shadow_from * w, n):
			if sole[i] > 0.0:
				fig[i] = 1
	# 4. alpha, ring by ring from the background inwards.
	var alpha := PackedFloat32Array()
	alpha.resize(n)
	var not_fig := PackedByteArray()
	not_fig.resize(n)
	var clear := PackedByteArray()
	clear.resize(n)
	for i in n:
		alpha[i] = 1.0 if fig[i] != 0 else 0.0
		not_fig[i] = 1 - fig[i]
		# Clear figure pixels: brighter than the background or outline-black.
		clear[i] = 1 if (fig[i] != 0 and (up[i] > int(o.bg_up) + 2 or dn[i] >= int(o.black_dn))) else 0
	var depth := Grid.distance(Grid.nearest(not_fig, w, h), w)
	var to_clear := Grid.distance(Grid.nearest(clear, w, h), w)
	var seen := not_fig.duplicate()  # pixels the alpha pass has looked at
	var came_from := PackedInt32Array()  # the peeled pixel a ring pixel was reached from
	came_from.resize(n)
	came_from.fill(-1)
	var edge_glow := {}  # pixels the glow edge rule made solid -> their glow alpha
	var frontier := PackedInt32Array()
	for i in n:
		if fig[i] != 0 and depth[i] <= 1.0:
			frontier.append(i)
			seen[i] = 1
	var reach: int = int(o.soft_reach)
	var span := float(int(o.solid_up) - int(o.bg_up))
	# How far (px) the glow peel has gone into a hard area: the background a glow lights
	# up between a hard polygon's edge and the body's outline is peeled as glow too.
	var entered := PackedInt32Array()
	entered.resize(n)
	entered.fill(0)
	for ring in maxi(int(o.rings), reach):
		var next := PackedInt32Array()
		var lowered := PackedInt32Array()
		for i in frontier:
			var j := came_from[i]
			var from_glow := int(o.hard_margin) > 0 and j >= 0 and (soft[j] != 0 or entered[j] > 0)
			if soft[i] == 0 and from_glow:
				if entered[j] >= int(o.hard_margin) or ring >= reach:
					continue
			elif ring >= (reach if soft[i] != 0 else int(o.rings)):
				continue
			var a := clampf((dn[i] - 11) / 6.0, 0.0, 1.0) * clampf(2.5 - to_clear[i], 0.0, 1.0)
			if soft[i] != 0 or from_glow:
				# Glow: the most transparent colour that explains the pixel. A glow is
				# smooth: a pixel clearly darker than the one before it and nearly as dark
				# as the background is the edge of something solid (a body outline seen
				# against the glow). A dimmer glow (the gap between two glowing blades)
				# goes on being peeled. Inside a hard area any sharp step down is the
				# body's edge.
				var r := float(px[i * 4])
				var g := float(px[i * 4 + 1])
				var b := float(px[i * 4 + 2])
				a = maxf(a, maxf(maxf((r - br) / (255.0 - br), (g - bgc) / (255.0 - bgc)), (b - bb) / (255.0 - bb)))
				if soft[i] == 0:
					entered[i] = entered[j] + 1
					if up[i] <= up[j] - int(o.edge_step):
						a = 1.0
				elif j >= 0 and up[i] <= up[j] - int(o.glow_step) and up[i] <= int(o.glow_dark) and a < 0.5:
					edge_glow[i] = a
					a = 1.0
			else:
				a = maxf(a, (up[i] - int(o.bg_up)) / span)
			if sole[i] > 0.0:
				a = sole[i]
			if keep[i] != 0:
				a = 1.0
			alpha[i] = clampf(a, 0.0, 1.0)
			if a < 0.5:
				lowered.append(i)
		for i in lowered:
			var x := i % w
			for q in [i - 1, i + 1, i - w, i + w]:
				if q < 0 or q >= n or absi(q % w - x) > 1:
					continue
				if seen[q] == 0:
					seen[q] = 1
					came_from[q] = i
					next.append(q)
		frontier = next
	# A glow edge with nothing unpeeled behind it was only texture inside the glow.
	for i in edge_glow:
		var x: int = i % w
		var backed := false
		for q in [i - 1, i + 1, i - w, i + w, i - w - 1, i - w + 1, i + w - 1, i + w + 1]:
			if q >= 0 and q < n and absi(q % w - x) <= 1 and seen[q] == 0:
				backed = true
				break
		if not backed:
			alpha[i] = clampf(edge_glow[i], 0.0, 1.0)
	for i in n:
		if sole[i] > 0.0:
			alpha[i] = minf(alpha[i], sole[i])
	# Aura specks: small dark blobs that touch the background and lie further than an
	# outline's width from any coloured pixel (the aura is black in spots).
	var coloured := PackedByteArray()
	coloured.resize(n)
	for i in n:
		coloured[i] = 1 if (fig[i] != 0 and up[i] > int(o.bg_up) + 2) else 0
	var to_colour := Grid.distance(Grid.nearest(coloured, w, h), w)
	var lone := PackedByteArray()
	lone.resize(n)
	for i in n:
		lone[i] = 1 if (fig[i] != 0 and coloured[i] == 0 and keep[i] == 0 and sole[i] == 0.0 and to_colour[i] > 2.5) else 0
	var blobs := Grid.components(lone, w, h, true)
	var touches := {}
	for i in n:
		if lone[i] != 0 and depth[i] <= 1.5:
			touches[blobs.label[i]] = true
	for i in n:
		if lone[i] != 0 and touches.has(blobs.label[i]) and blobs.size[blobs.label[i]] <= int(o.speck):
			alpha[i] = 0.0
	# Where the glow peel went into a hard area it stops at the outline pixel by pixel,
	# which leaves a comb: a solid outline pixel sticking out on one row, a peeled one on
	# the next. Inside that band the solid edge is opened (teeth narrower than 3 px go
	# back to their glow alpha) and closed (1 px notches between solid pixels are filled),
	# so the body's edge against the glow is a line and stays one when a limb moves.
	if int(o.hard_margin) > 0:
		var not_hard := PackedByteArray()
		not_hard.resize(n)
		for i in n:
			not_hard[i] = 1 - hard[i]
		var to_soft := Grid.distance(Grid.nearest(not_hard, w, h), w)
		var band := PackedByteArray()
		band.resize(n)
		var solid_band := PackedByteArray()
		solid_band.resize(n)
		for i in n:
			band[i] = 1 if (hard[i] != 0 and fig[i] != 0 and to_soft[i] <= float(o.hard_margin) + 2.0) else 0
			solid_band[i] = 1 if alpha[i] >= 0.5 else 0
		var opened := _dilate(_erode(solid_band, w, h), w, h)
		var closed := _erode(_dilate(opened, w, h), w, h)
		for i in n:
			if band[i] == 0 or keep[i] != 0:
				continue
			if solid_band[i] != 0 and closed[i] == 0:
				# A tooth: the glow it stood in.
				var r := float(px[i * 4])
				var g := float(px[i * 4 + 1])
				var b := float(px[i * 4 + 2])
				alpha[i] = clampf(maxf(maxf((r - br) / (255.0 - br), (g - bgc) / (255.0 - bgc)), (b - bb) / (255.0 - bb)), 0.0, 0.49)
			elif solid_band[i] == 0 and closed[i] != 0:
				alpha[i] = 1.0
	# Dust: faint pixels (alpha < 0.5) more than `dust` px from any half-solid pixel,
	# outside the glow (left over in gaps by the alpha pass).
	if float(o.dust) > 0.0:
		var half := PackedByteArray()
		half.resize(n)
		for i in n:
			half[i] = 1 if alpha[i] >= 0.5 else 0
		var to_half := Grid.distance(Grid.nearest(half, w, h), w)
		for i in n:
			if alpha[i] > 0.0 and alpha[i] < 0.5 and soft[i] == 0 and keep[i] == 0 and sole[i] == 0.0 and to_half[i] > float(o.dust):
				alpha[i] = 0.0
	var out := PackedByteArray()
	out.resize(n * 4)
	out.fill(0)
	var solid := PackedByteArray()
	solid.resize(n)
	for i in n:
		solid[i] = 1 if alpha[i] >= 0.04 else 0
	# Drop specks the alpha pass cut loose.
	solid = _largest(solid, w, h)
	var x0 := w
	var y0 := h
	var x1 := -1
	var y1 := -1
	var fade := float(o.edge_fade)
	for i in n:
		if solid[i] == 0:
			continue
		var a := alpha[i]
		# Un-mix the background so the pixel over the sheet's navy gives the sheet back.
		out[i * 4] = int(round(clampf(br + (px[i * 4] - br) / a, 0.0, 255.0)))
		out[i * 4 + 1] = int(round(clampf(bgc + (px[i * 4 + 1] - bgc) / a, 0.0, 255.0)))
		out[i * 4 + 2] = int(round(clampf(bb + (px[i * 4 + 2] - bb) / a, 0.0, 255.0)))
		# A glow the panel's edge cuts off fades out towards it instead of ending in a line.
		if fade > 0.0 and soft[i] != 0:
			var x := i % w
			var y := i / w
			a *= clampf((mini(mini(x, w - 1 - x), mini(y, h - 1 - y)) + 0.5) / fade, 0.0, 1.0)
		out[i * 4 + 3] = int(round(a * 255.0))
		x0 = mini(x0, i % w)
		y0 = mini(y0, i / w)
		x1 = maxi(x1, i % w)
		y1 = maxi(y1, i / w)
	var img := Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, out)
	return {"img": img, "rect": Rect2i(x0, y0, x1 - x0 + 1, y1 - y0 + 1), "bg": Color8(br, bgc, bb), "holes": holes}


## Background pieces the figure encloses (not connected to the panel's edge). Pieces of
## at most `fill` px with no pixel in a glow (`soft`) or `drop` area and none of the
## `gaps` points are given back to the figure (is_bg cleared). Returns [{"rect":
## Rect2i, "size": px, "filled": bool, "at": its first pixel (row by row)}].
static func _holes(is_bg: PackedByteArray, drop: PackedByteArray, soft: PackedByteArray, fill: int, gaps: Array,
		w: int, h: int) -> Array:
	var comp := Grid.components(is_bg, w, h, true)
	var edge := {}  # pieces on the panel's edge: the open background
	for i in Grid.border(w, h):
		if comp.label[i] >= 0:
			edge[comp.label[i]] = true
	var blocked := {}  # pieces touching a glow or drop area, or named as gaps
	for p in gaps:
		var at := int(p[1]) * w + int(p[0])
		if comp.label[at] >= 0:
			blocked[comp.label[at]] = true
		else:
			push_warning("extract: gap point %s is not on an enclosed background piece" % [p])
	var boxes := {}
	var first := {}
	for i in w * h:
		var id: int = comp.label[i]
		if id < 0 or edge.has(id):
			continue
		if soft[i] != 0 or drop[i] != 0:
			blocked[id] = true
		var p := Vector2i(i % w, i / w)
		if not boxes.has(id):
			first[id] = p
		boxes[id] = (boxes[id] as Rect2i).expand(p) if boxes.has(id) else Rect2i(p, Vector2i.ZERO)
	var out := []
	var fill_ids := {}
	for id in boxes:
		var r: Rect2i = boxes[id]
		var filled: bool = not blocked.has(id) and comp.size[id] <= fill
		out.append({"rect": Rect2i(r.position, r.size + Vector2i.ONE), "size": comp.size[id], "filled": filled,
				"at": first[id]})
		if filled:
			fill_ids[id] = true
	for i in w * h:
		if fill_ids.has(comp.label[i]):
			is_bg[i] = 0
	return out


## Median colour of the panel's edge pixels: [r, g, b] in 0..255.
static func _border_median(px: PackedByteArray, w: int, h: int) -> Array:
	var chans := [[], [], []]
	for i in Grid.border(w, h):
		for c in 3:
			chans[c].append(px[i * 4 + c])
	var out := []
	for c in 3:
		chans[c].sort()
		out.append(chans[c][chans[c].size() / 2])
	return out


static func _union(polys: Array, w: int, h: int) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(w * h)
	out.fill(0)
	for p in polys:
		var m := Grid.polygon(p, w, h)
		for i in w * h:
			if m[i] != 0:
				out[i] = 1
	return out


## 3 x 3 erosion / dilation of a mask.
static func _erode(mask: PackedByteArray, w: int, h: int) -> PackedByteArray:
	return _morph(mask, w, h, true)


static func _dilate(mask: PackedByteArray, w: int, h: int) -> PackedByteArray:
	return _morph(mask, w, h, false)


static func _morph(mask: PackedByteArray, w: int, h: int, erode: bool) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(w * h)
	for y in h:
		for x in w:
			var v := 1 if erode else 0
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					var qx := x + dx
					var qy := y + dy
					var m := 0
					if qx >= 0 and qy >= 0 and qx < w and qy < h:
						m = mask[qy * w + qx]
					if erode and m == 0:
						v = 0
					elif not erode and m != 0:
						v = 1
			out[y * w + x] = v
	return out


static func _largest(mask: PackedByteArray, w: int, h: int) -> PackedByteArray:
	var comp := Grid.components(mask, w, h, true)
	var best := -1
	for id in comp.size.size():
		if best < 0 or comp.size[id] > comp.size[best]:
			best = id
	var out := PackedByteArray()
	out.resize(w * h)
	for i in w * h:
		out[i] = 1 if (best >= 0 and comp.label[i] == best) else 0
	return out
