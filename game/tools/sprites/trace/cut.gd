extends RefCounted
## Cuts a native figure into the parts of the cutout rig (phase 17) with the ownership
## rules of cutout.gd: a pixel belongs to the first outline that holds it and passes
## its colour filter, else to the nearest body bone; accessories are outlines of their
## own. "Nearest" is measured along the drawing here: a step costs more the more the
## colour changes (`line_cost`), so a cut follows the armor's own drawn lines instead of
## slicing a plate in two, and never jumps a gap. `seeds` (points or polylines of a
## part) grow like bones: a point inside a plate, a cape or a wing claims it. The
## borders are then tidied (mode filter, thin strips to the part they lie against,
## islands to the part round them).
## Unlike the 2x cut, every part is then EXTENDED under the parts drawn in front
## of it: the pixels a front part owns that lie within `extend` px of the part along
## such pixels (and an accessory's `fill` outline: a cape's top behind the body) are
## painted with the part's own colours from just inside its edge, with an outline on
## the extension's own edge, so no hole opens when a joint turns. At rest the front
## parts cover the extension pixel for pixel, so the composite is still the figure.
## The sheet's head is an outline like any other ("head"), but its pixels are dropped:
## IX's own head is drawn separately.

const Grid = preload("res://tools/sprites/trace/grid.gd")
const Cutout = preload("res://tools/sprites/cutout.gd")

## IX's sprite layers, back to front (ix_cutout_model.gd LAYERS).
const LAYERS := ["wings", "far_arm", "far_leg", "body", "near_leg", "head", "near_arm"]


## Part names back to front: layer order, inside a layer the accessories marked
## "behind", the body parts (cutout.gd LAYER_PARTS), then the other accessories.
static func draw_order(accessories: Dictionary) -> Array:
	var out := []
	for layer in LAYERS:
		for name in accessories:
			if accessories[name].layer == layer and accessories[name].get("behind", false):
				out.append(name)
		out.append_array(Cutout.LAYER_PARTS.get(layer, []))
		for name in accessories:
			if accessories[name].layer == layer and not accessories[name].get("behind", false):
				out.append(name)
	return out


## `fig`: the figure on its canvas (RGBA8). `spec`: joints, outlines ([[part, polygon,
## colour filter?], ...] in order), seeds ([[part, point or polyline], ...]),
## accessories (with optional "fill" polygons), extend (px, default 9; or {part: px,
## "": default}), head_reach ({part: px} a part may continue into the removed head,
## default none), line_cost (default 24), smooth (mode filter passes, default 2), thin
## (strip half width, default 2), speck (px, default 60), island (px, default 400).
## Returns {"order": names back to front, "parts": {name: Image (canvas size)},
## "owner": PackedInt32Array (index into order per pixel, -1 = no figure),
## "extended": {name: px added}, "ext_masks": {name: mask of the added pixels},
## "outline": the figure's outline colour}.
static func cut(fig: Image, spec: Dictionary) -> Dictionary:
	var w := fig.get_width()
	var h := fig.get_height()
	var n := w * h
	var px := fig.get_data()
	var joints := {}
	for k in spec.joints:
		joints[k] = Vector2(spec.joints[k][0], spec.joints[k][1])
	var accessories: Dictionary = spec.get("accessories", {})
	var order := draw_order(accessories)
	var index := {}
	for i in order.size():
		index[order[i]] = i
	# Outlines as masks.
	var outlines := []
	for entry in spec.get("outlines", []):
		outlines.append([entry[0], Grid.polygon(entry[1], w, h), entry[2] if entry.size() > 2 else {}])
	var bones := []
	for def in Cutout.PARTS:
		if def[0] != "head":
			bones.append([index[def[0]], joints[def[1]], joints[def[2]], float(Cutout.BONE_REACH[def[0]])])
	# Ownership by outline; the rest is left to the bones.
	var owner := PackedInt32Array()
	owner.resize(n)
	owner.fill(-1)
	var open := PackedByteArray()
	open.resize(n)
	open.fill(0)
	for i in n:
		if px[i * 4 + 3] == 0:
			continue
		var c := Color8(px[i * 4], px[i * 4 + 1], px[i * 4 + 2])
		var who := -1
		for o in outlines:
			if o[1][i] != 0 and Cutout._passes(c, o[2]):
				who = index.get(o[0], -1)
				break
		owner[i] = who
		open[i] = 1 if who < 0 else 0
	# Seeds: the bones, the spec's extra points / polylines, and every pixel an outline
	# gave to a part. The outline pixels only grow `fringe` far: enough for the soft edge
	# of a cape to go to the cape and not to a leg bone, not enough to take a leg plate.
	var head: int = index.get("head", -1)
	var speed := PackedFloat32Array()
	speed.resize(order.size())
	speed.fill(1.0)
	var seed := PackedInt32Array()
	seed.resize(n)
	for i in n:
		seed[i] = owner[i] if owner[i] != head else -1
	for b in bones:
		speed[b[0]] = b[3]
		for i in _line_pixels([b[1], b[2]], w, h):
			if open[i] != 0:
				seed[i] = b[0]
	for entry in spec.get("seeds", []):
		if not index.has(entry[0]):
			continue
		var pts := []
		if typeof(entry[1][0]) == TYPE_ARRAY:
			for p in entry[1]:
				pts.append(Vector2(p[0], p[1]))
		else:
			pts.append(Vector2(entry[1][0], entry[1][1]))
		for i in _line_pixels(pts, w, h):
			if open[i] != 0:
				seed[i] = index[entry[0]]
	var grown := _grow(px, w, h, open, seed, speed, float(spec.get("line_cost", 24.0)), float(spec.get("fringe", 5.0)))
	for i in n:
		if open[i] == 0:
			continue
		var who := grown[i]
		if who < 0:
			# Cut off from every seed (an island behind the removed head): plain distance.
			var q := Vector2(i % w + 0.5, i / w + 0.5)
			var bd := INF
			for b in bones:
				var d: float = q.distance_to(Geometry2D.get_closest_point_to_segment(q, b[1], b[2])) / b[3]
				if d < bd:
					bd = d
					who = b[0]
		owner[i] = who
	# Tidy the borders the growth left: a mode filter over the grown pixels, thin strips
	# (a neighbour's outline left on a part's edge) to the part they lie against, then
	# islands to the part round them.
	var locked := PackedByteArray()
	locked.resize(n)
	for i in n:
		locked[i] = 1 if (open[i] == 0 and owner[i] >= 0 and accessories.has(order[owner[i]])) else 0
	for pass_i in int(spec.get("smooth", 2)):
		_mode_filter(owner, locked, w, h, head)
	_thin_strips(owner, locked, w, h, order.size(), head, float(spec.get("thin", 2.0)))
	_merge_specks(owner, locked, w, h, order.size(), int(spec.get("speck", 60)), head, int(spec.get("island", 400)))
	var line_col := _outline_colour(px, w, h)
	# Part images.
	var parts := {}
	var extended := {}
	var ext_masks := {}
	var ext = spec.get("extend", 9.0)
	var head_reach: Dictionary = spec.get("head_reach", {})
	for k in order.size():
		var name: String = order[k]
		var out := PackedByteArray()
		out.resize(n * 4)
		out.fill(0)
		var mine := PackedByteArray()
		mine.resize(n)
		mine.fill(0)
		var count := 0
		if k != head:
			for i in n:
				if owner[i] == k:
					mine[i] = 1
					count += 1
					out[i * 4] = px[i * 4]
					out[i * 4 + 1] = px[i * 4 + 1]
					out[i * 4 + 2] = px[i * 4 + 2]
					out[i * 4 + 3] = px[i * 4 + 3]
		extended[name] = 0
		var added := PackedByteArray()
		if count > 0:
			var reach: float = float(ext.get(name, ext.get("", 9.0))) if typeof(ext) == TYPE_DICTIONARY else float(ext)
			var fill := PackedByteArray()
			if accessories.has(name) and accessories[name].has("fill"):
				fill = Grid.polygon(accessories[name].fill, w, h)
			added = _extend(out, px, mine, owner, k, head, reach, float(head_reach.get(name, 0.0)), fill, line_col, w, h)
			for i in n:
				extended[name] += added[i]
		ext_masks[name] = added
		parts[name] = Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, out)
	return {"order": order, "parts": parts, "owner": owner, "extended": extended, "ext_masks": ext_masks,
			"outline": line_col}


## The figure's outline colour: the median of its solid pixels on the silhouette edge.
static func _outline_colour(px: PackedByteArray, w: int, h: int) -> Color:
	var chans := [[], [], []]
	for y in range(1, h - 1):
		for x in range(1, w - 1):
			var i := y * w + x
			if px[i * 4 + 3] < 250:
				continue
			if px[(i - 1) * 4 + 3] < 128 or px[(i + 1) * 4 + 3] < 128 or px[(i - w) * 4 + 3] < 128 or px[(i + w) * 4 + 3] < 128:
				for c in 3:
					chans[c].append(px[i * 4 + c])
	if chans[0].is_empty():
		return Color("0b0f20")
	var out := []
	for c in 3:
		chans[c].sort()
		out.append(chans[c][chans[c].size() / 2])
	return Color8(out[0], out[1], out[2])


## Pixel indices along a polyline (a single point gives one pixel).
static func _line_pixels(pts: Array, w: int, h: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	var seen := {}
	for k in maxi(pts.size() - 1, 1):
		var a: Vector2 = pts[k]
		var b: Vector2 = pts[mini(k + 1, pts.size() - 1)]
		var steps := int(a.distance_to(b) * 2.0) + 1
		for s in steps + 1:
			var p := a.lerp(b, s / float(steps))
			var x := int(floor(p.x))
			var y := int(floor(p.y))
			if x < 0 or y < 0 or x >= w or y >= h:
				continue
			var i := y * w + x
			if not seen.has(i):
				seen[i] = true
				out.append(i)
	return out


## Grows the seeds (`seed`: label per pixel, -1 = none) over the `open` pixels at once
## (Dijkstra); a pixel takes the label that reaches it first. A step costs its length
## divided by the label's `speed`, times 1 + line_cost * the colour change across it
## (0..1), so fronts spread fast inside a plate and are held up at drawn lines.
## Seeds on pixels that are not open (owned through an outline) only reach `fringe` far.
static func _grow(px: PackedByteArray, w: int, h: int, open: PackedByteArray, seed: PackedInt32Array, speed: PackedFloat32Array,
		line_cost: float, fringe: float) -> PackedInt32Array:
	var n := w * h
	var label := seed.duplicate()
	var cost := PackedFloat32Array()
	cost.resize(n)
	cost.fill(1e9)
	var limited := PackedByteArray()
	limited.resize(n)
	limited.fill(0)
	# Binary heap of (cost, pixel); stale entries are skipped when popped. All seeds
	# start at cost 0, so appending them keeps the heap valid.
	var hc := PackedFloat32Array()
	var hi := PackedInt32Array()
	for i in n:
		if seed[i] >= 0:
			cost[i] = 0.0
			limited[i] = 1 if open[i] == 0 else 0
			hc.append(0.0)
			hi.append(i)
	var offs := [[-1, 0, 1.0], [1, 0, 1.0], [0, -1, 1.0], [0, 1, 1.0], [-1, -1, 1.414], [1, -1, 1.414], [-1, 1, 1.414], [1, 1, 1.414]]
	while not hc.is_empty():
		# Pop the cheapest entry.
		var c := hc[0]
		var i := hi[0]
		var last := hc.size() - 1
		var lc := hc[last]
		var li := hi[last]
		hc.remove_at(last)
		hi.remove_at(last)
		if last > 0:
			var k := 0
			while true:
				var a := k * 2 + 1
				if a >= last:
					break
				if a + 1 < last and hc[a + 1] < hc[a]:
					a += 1
				if hc[a] >= lc:
					break
				hc[k] = hc[a]
				hi[k] = hi[a]
				k = a
			hc[k] = lc
			hi[k] = li
		if c > cost[i]:
			continue
		var lab := label[i]
		var x := i % w
		var y := i / w
		var r := px[i * 4]
		var g := px[i * 4 + 1]
		var b := px[i * 4 + 2]
		for o in offs:
			var qx: int = x + o[0]
			var qy: int = y + o[1]
			if qx < 0 or qy < 0 or qx >= w or qy >= h:
				continue
			var q := qy * w + qx
			if open[q] == 0:
				continue
			var diff := maxi(maxi(absi(px[q * 4] - r), absi(px[q * 4 + 1] - g)), absi(px[q * 4 + 2] - b)) / 255.0
			var nc: float = c + o[2] / speed[lab] * (1.0 + line_cost * diff)
			if limited[i] != 0 and nc > fringe:
				continue
			if nc < cost[q]:
				cost[q] = nc
				label[q] = lab
				limited[q] = limited[i]
				# Push.
				var k := hc.size()
				hc.append(nc)
				hi.append(q)
				while k > 0:
					var parent := (k - 1) / 2
					if hc[parent] <= nc:
						break
					hc[k] = hc[parent]
					hi[k] = hi[parent]
					k = parent
				hc[k] = nc
				hi[k] = q
	return label


## One pass of a 5 x 5 mode filter on the owners (pixels in `locked` and the removed
## head keep theirs, and are not counted): ragged borders become smooth.
static func _mode_filter(owner: PackedInt32Array, locked: PackedByteArray, w: int, h: int, head: int) -> void:
	var n := w * h
	var prev := owner.duplicate()
	for i in n:
		var o := prev[i]
		if o < 0 or o == head or locked[i] != 0:
			continue
		var x := i % w
		var y := i / w
		var votes := {}
		for dy in range(-2, 3):
			for dx in range(-2, 3):
				var qx := x + dx
				var qy := y + dy
				if qx < 0 or qy < 0 or qx >= w or qy >= h:
					continue
				var q := prev[qy * w + qx]
				if q < 0 or q == head:
					continue
				votes[q] = votes.get(q, 0) + 1
		var best := o
		for v in votes:
			if votes[v] > votes.get(best, 0):
				best = v
		owner[i] = best


## Thin strips of a part (narrower than 2 * `thin` px: an outline of the neighbouring
## part that the cut left on this side) go to the other part they touch, so no whisker
## swings out with a limb. Repeated a few times so a strip is taken from its touching
## side outwards.
static func _thin_strips(owner: PackedInt32Array, locked: PackedByteArray, w: int, h: int, count: int, head: int, thin: float) -> void:
	var n := w * h
	for k in count:
		if k == head:
			continue
		var mask := PackedByteArray()
		mask.resize(n)
		var other := PackedByteArray()
		other.resize(n)
		var any := false
		for i in n:
			mask[i] = 1 if owner[i] == k else 0
			other[i] = 1 - mask[i]
			any = any or mask[i] != 0
		if not any:
			continue
		# Opening: the part's core (deeper than `thin`) grown back by `thin`.
		var depth := Grid.distance(Grid.nearest(other, w, h), w)
		var core := PackedByteArray()
		core.resize(n)
		var has_core := false
		for i in n:
			core[i] = 1 if (mask[i] != 0 and depth[i] > thin) else 0
			has_core = has_core or core[i] != 0
		if not has_core:
			continue
		var to_core := Grid.distance(Grid.nearest(core, w, h), w)
		var strip := PackedInt32Array()
		for i in n:
			if mask[i] != 0 and locked[i] == 0 and to_core[i] > thin + 1.0:
				strip.append(i)
		for round_i in 4:
			var left := PackedInt32Array()
			var moves := {}
			for i in strip:
				var x := i % w
				var votes := {}
				for q in [i - 1, i + 1, i - w, i + w, i - w - 1, i - w + 1, i + w - 1, i + w + 1]:
					if q < 0 or q >= n or absi(q % w - x) > 1:
						continue
					var o := owner[q]
					if o >= 0 and o != k and o != head:
						votes[o] = votes.get(o, 0) + 1
				var best := -1
				for v in votes:
					if best < 0 or votes[v] > votes[best]:
						best = v
				if best >= 0:
					moves[i] = best
				else:
					left.append(i)
			for i in moves:
				owner[i] = moves[i]
			strip = left
			if moves.is_empty():
				break


## Small islands of a part (cut off by an outline or by the bone rule) join the part
## they touch most, so nothing trails behind a moving limb and no pixel is lost.
## Bigger islands (up to `island` px) join the part round them when that one part holds
## at least 60 % of their rim (the background counts against it): a piece drawn inside
## another part moves with it instead of floating off when the limb turns.
static func _merge_specks(owner: PackedInt32Array, locked: PackedByteArray, w: int, h: int, count: int, speck: int, head: int,
		island := 400) -> void:
	var n := w * h
	for k in count:
		if k == head:
			continue
		var mask := PackedByteArray()
		mask.resize(n)
		for i in n:
			mask[i] = 1 if owner[i] == k else 0
		var comp := Grid.components(mask, w, h, true)
		if comp.size.size() < 2:
			continue
		var biggest := 0
		for id in comp.size.size():
			if comp.size[id] > comp.size[biggest]:
				biggest = id
		# Votes of the neighbouring owners per island, and the length of its rim.
		var votes := {}
		var rim := {}
		var pinned := {}  # islands an outline gave to an accessory: they stay
		for i in n:
			var id: int = comp.label[i]
			if id < 0 or id == biggest or comp.size[id] > island:
				continue
			if locked[i] != 0:
				pinned[id] = true
			var x := i % w
			for q in [i - 1, i + 1, i - w, i + w]:
				if q < 0 or q >= n or absi(q % w - x) > 1 or owner[q] == k:
					continue
				rim[id] = rim.get(id, 0) + 1
				var o := owner[q]
				if o >= 0 and o != head:
					if not votes.has(id):
						votes[id] = {}
					votes[id][o] = votes[id].get(o, 0) + 1
		var target := {}
		for id in votes:
			var best := -1
			for o in votes[id]:
				if best < 0 or votes[id][o] > votes[id][best]:
					best = o
			if comp.size[id] <= speck or (not pinned.has(id) and votes[id][best] >= 0.6 * float(rim[id])):
				target[id] = best
		for i in n:
			var id: int = comp.label[i]
			if id >= 0 and target.has(id):
				owner[i] = target[id]


## Paints part `k` under the parts in front of it, so no hole opens when a joint turns:
## the pixels a front part owns solidly that the part reaches within `reach` px going
## through such pixels only (never across a gap), every such pixel inside `fill` (an
## accessory's hidden area: a cape's top behind the body) and, `head_reach` deep, the
## pixels of the removed sheet head. A pixel takes the tone of the part where the path
## to it leaves the part's inside (2.5 px from its edge, which often holds a
## neighbour's dark outline): the median of the inside colours round that point. The
## tones are blended into each other and the extension's own edge gets the figure's
## outline colour, so a piece that swings out shows a drawn edge, not a cut.
## Returns the mask of the added pixels.
static func _extend(out: PackedByteArray, px: PackedByteArray, mine: PackedByteArray, owner: PackedInt32Array,
		k: int, head: int, reach: float, head_reach: float, fill: PackedByteArray, line_col: Color, w: int, h: int) -> PackedByteArray:
	var n := w * h
	# Where the part may continue, and how far from the part.
	var limit := PackedFloat32Array()
	limit.resize(n)
	limit.fill(-1.0)
	for i in n:
		if mine[i] != 0:
			continue
		var o := owner[i]
		if head >= 0 and o == head:
			if head_reach > 0.0:
				limit[i] = head_reach
		elif o > k and px[i * 4 + 3] >= 255:
			limit[i] = 1e9 if (not fill.is_empty() and fill[i] != 0) else reach
	var added: PackedByteArray = _dijkstra(mine, limit, w, h).reached
	for i in n:
		if mine[i] != 0:
			added[i] = 0
	# A smooth edge: a majority vote of the 3 x 3 block (part or extension) decides,
	# among the pixels the extension may take, so spurs go and dents fill.
	var near := PackedByteArray()
	near.resize(n)
	for i in n:
		near[i] = 1 if (added[i] != 0 and limit[i] >= 0.0) else 0
	var may := Grid.distance(Grid.nearest(near, w, h), w)
	for pass_i in 2:
		var prev := added.duplicate()
		for i in n:
			if mine[i] != 0 or limit[i] < 0.0 or may[i] > 1.5:
				continue
			var x := i % w
			var cnt := 0
			for q in [i, i - 1, i + 1, i - w, i + w, i - w - 1, i - w + 1, i + w - 1, i + w + 1]:
				if q >= 0 and q < n and absi(q % w - x) <= 1 and (prev[q] != 0 or mine[q] != 0):
					cnt += 1
			added[i] = 1 if cnt >= 5 else 0
	# The vote can cut a thin neck: a lobe of extension that no longer touches the part
	# would float off when the part in front of it moves. Only what still hangs on goes.
	var body := PackedByteArray()
	body.resize(n)
	var starts := PackedInt32Array()
	for i in n:
		body[i] = 1 if (mine[i] != 0 or added[i] != 0) else 0
		if mine[i] != 0:
			starts.append(i)
	var hangs := Grid.flood(body, w, h, starts, true)
	for i in n:
		if added[i] != 0 and hangs[i] == 0:
			added[i] = 0
	# Colour sources: the part's solid pixels well inside it.
	var other := PackedByteArray()
	other.resize(n)
	for i in n:
		other[i] = 1 - mine[i]
	var inner := Grid.distance(Grid.nearest(other, w, h), w)
	var source := PackedByteArray()
	source.resize(n)
	for min_inner in [2.5, 1.0, 0.0]:
		var any := false
		for i in n:
			source[i] = 1 if (mine[i] != 0 and inner[i] >= min_inner and px[i * 4 + 3] >= (250 if min_inner > 0.0 else 1)) else 0
			any = any or source[i] != 0
		if any:
			break
	# The source each added pixel is reached from, going through the part and the extension.
	var through := PackedFloat32Array()
	through.resize(n)
	for i in n:
		through[i] = 1e9 if (mine[i] != 0 or added[i] != 0) else -1.0
	var origin: PackedInt32Array = _dijkstra(source, through, w, h).origin
	var list := PackedInt32Array()
	var tone := {}
	for i in n:
		if added[i] == 0:
			continue
		var s := origin[i]
		if s < 0:
			added[i] = 0
			continue
		if not tone.has(s):
			tone[s] = _median(px, source, s, w, h, 3)
		var col: Array = tone[s]
		out[i * 4] = col[0]
		out[i * 4 + 1] = col[1]
		out[i * 4 + 2] = col[2]
		out[i * 4 + 3] = 255
		list.append(i)
	# Blend the tones into each other (extension pixels only).
	for pass_i in 4:
		var prev := out.duplicate()
		for i in list:
			var x := i % w
			var y := i / w
			var r := 0
			var g := 0
			var b := 0
			var cnt := 0
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					var qx := x + dx
					var qy := y + dy
					if qx < 0 or qy < 0 or qx >= w or qy >= h:
						continue
					var q := qy * w + qx
					if added[q] != 0:
						r += prev[q * 4]
						g += prev[q * 4 + 1]
						b += prev[q * 4 + 2]
						cnt += 1
			if cnt > 0:
				out[i * 4] = r / cnt
				out[i * 4 + 1] = g / cnt
				out[i * 4 + 2] = b / cnt
	# The extension's edge (next to anything that is neither the part nor the extension)
	# takes the outline colour, the ring inside it half of it.
	var edge := PackedByteArray()
	edge.resize(n)
	edge.fill(0)
	for i in list:
		var x := i % w
		var y := i / w
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				var qx := x + dx
				var qy := y + dy
				if qx < 0 or qy < 0 or qx >= w or qy >= h:
					edge[i] = 1
					continue
				var q := qy * w + qx
				if mine[q] == 0 and added[q] == 0:
					edge[i] = 1
	for i in list:
		var t := 0.0
		if edge[i] != 0:
			t = 0.9
		else:
			var x := i % w
			for q in [i - 1, i + 1, i - w, i + w]:
				if q >= 0 and q < n and absi(q % w - x) <= 1 and edge[q] != 0:
					t = 0.45
					break
		if t > 0.0:
			out[i * 4] = int(lerpf(out[i * 4], line_col.r8, t))
			out[i * 4 + 1] = int(lerpf(out[i * 4 + 1], line_col.g8, t))
			out[i * 4 + 2] = int(lerpf(out[i * 4 + 2], line_col.b8, t))
	return added


## Shortest paths (8-neighbour steps) from every `seeds` pixel. A pixel can be entered
## when its path length stays within its `limit` (negative: never). Returns
## {"reached": PackedByteArray, "origin": PackedInt32Array (the seed each pixel is
## reached from, -1 = none)}.
static func _dijkstra(seeds: PackedByteArray, limit: PackedFloat32Array, w: int, h: int) -> Dictionary:
	var n := w * h
	var cost := PackedFloat32Array()
	cost.resize(n)
	cost.fill(1e30)
	var origin := PackedInt32Array()
	origin.resize(n)
	origin.fill(-1)
	var reached := PackedByteArray()
	reached.resize(n)
	reached.fill(0)
	var hc := PackedFloat32Array()
	var hi := PackedInt32Array()
	for i in n:
		if seeds[i] != 0:
			cost[i] = 0.0
			origin[i] = i
			reached[i] = 1
			hc.append(0.0)
			hi.append(i)
	var offs := [[-1, 0, 1.0], [1, 0, 1.0], [0, -1, 1.0], [0, 1, 1.0], [-1, -1, 1.414], [1, -1, 1.414], [-1, 1, 1.414], [1, 1, 1.414]]
	while not hc.is_empty():
		var c := hc[0]
		var i := hi[0]
		var last := hc.size() - 1
		var lc := hc[last]
		var li := hi[last]
		hc.remove_at(last)
		hi.remove_at(last)
		if last > 0:
			var k := 0
			while true:
				var a := k * 2 + 1
				if a >= last:
					break
				if a + 1 < last and hc[a + 1] < hc[a]:
					a += 1
				if hc[a] >= lc:
					break
				hc[k] = hc[a]
				hi[k] = hi[a]
				k = a
			hc[k] = lc
			hi[k] = li
		if c > cost[i]:
			continue
		var x := i % w
		var y := i / w
		for o in offs:
			var qx: int = x + o[0]
			var qy: int = y + o[1]
			if qx < 0 or qy < 0 or qx >= w or qy >= h:
				continue
			var q := qy * w + qx
			var nc: float = c + o[2]
			if seeds[q] != 0 or nc > limit[q] or nc >= cost[q]:
				continue
			cost[q] = nc
			origin[q] = origin[i]
			reached[q] = 1
			var k := hc.size()
			hc.append(nc)
			hi.append(q)
			while k > 0:
				var parent := (k - 1) / 2
				if hc[parent] <= nc:
					break
				hc[k] = hc[parent]
				hi[k] = hi[parent]
				k = parent
			hc[k] = nc
			hi[k] = q
	return {"reached": reached, "origin": origin}


## Median colour [r, g, b] of the `mask` pixels within `radius` of pixel `s`.
static func _median(px: PackedByteArray, mask: PackedByteArray, s: int, w: int, h: int, radius: int) -> Array:
	var chans := [[], [], []]
	var sx := s % w
	var sy := s / w
	for y in range(maxi(sy - radius, 0), mini(sy + radius, h - 1) + 1):
		for x in range(maxi(sx - radius, 0), mini(sx + radius, w - 1) + 1):
			var q := y * w + x
			if mask[q] != 0:
				chans[0].append(px[q * 4])
				chans[1].append(px[q * 4 + 1])
				chans[2].append(px[q * 4 + 2])
	if chans[0].is_empty():
		return [px[s * 4], px[s * 4 + 1], px[s * 4 + 2]]
	var out := []
	for c in 3:
		chans[c].sort()
		out.append(chans[c][chans[c].size() / 2])
	return out
