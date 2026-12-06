extends RefCounted
## Cuts a native figure into the parts of the cutout rig (phase 17) with the ownership
## rules of cutout.gd: a pixel belongs to the first outline that holds it and passes
## its colour filter, else to the nearest body bone; accessories are outlines of their
## own. "Nearest" is measured along the drawing here: a step costs more the more the
## colour changes (`line_cost`), so a cut follows the armor's own drawn lines instead of
## slicing a plate in two, and never jumps a gap. `seeds` (points or polylines of a
## part) grow like bones: a point inside a plate, a cape or a wing claims it.
## Unlike the 2x cut, every part is then EXTENDED under the parts drawn in front
## of it: the pixels within `extend` px that a front part owns (and an accessory's
## `fill` outline: a cape's top behind the body) are painted with the part's own
## nearest colours, so no hole opens when a joint turns. At rest the front parts cover
## the extension pixel for pixel, so the composite is still the figure.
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
## "": default}), line_cost (default 24), speck (px, default 24).
## Returns {"order": names back to front, "parts": {name: Image (canvas size)},
## "owner": PackedInt32Array (index into order per pixel, -1 = no figure),
## "extended": {name: px added}}.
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
	_merge_specks(owner, w, h, order.size(), int(spec.get("speck", 24)), head)
	# Part images.
	var parts := {}
	var extended := {}
	var ext = spec.get("extend", 9.0)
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
		if count > 0:
			var reach: float = float(ext.get(name, ext.get("", 9.0))) if typeof(ext) == TYPE_DICTIONARY else float(ext)
			var fill := PackedByteArray()
			if accessories.has(name) and accessories[name].has("fill"):
				fill = Grid.polygon(accessories[name].fill, w, h)
			extended[name] = _extend(out, px, mine, owner, k, head, reach, fill, w, h)
		parts[name] = Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, out)
	return {"order": order, "parts": parts, "owner": owner, "extended": extended}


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


## Small islands of a part (cut off by an outline or by the bone rule) join the part
## they touch most, so nothing trails behind a moving limb and no pixel is lost.
static func _merge_specks(owner: PackedInt32Array, w: int, h: int, count: int, speck: int, head: int) -> void:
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
		# Votes of the neighbouring owners per island.
		var votes := {}
		for i in n:
			var id: int = comp.label[i]
			if id < 0 or id == biggest or comp.size[id] > speck:
				continue
			var x := i % w
			for q in [i - 1, i + 1, i - w, i + w]:
				if q < 0 or q >= n or absi(q % w - x) > 1:
					continue
				var o := owner[q]
				if o >= 0 and o != k and o != head:
					if not votes.has(id):
						votes[id] = {}
					votes[id][o] = votes[id].get(o, 0) + 1
		var target := {}
		for id in votes:
			var best := -1
			for o in votes[id]:
				if best < 0 or votes[id][o] > votes[id][best]:
					best = o
			target[id] = best
		for i in n:
			var id: int = comp.label[i]
			if id >= 0 and target.has(id):
				owner[i] = target[id]


## Paints part `k` under the parts in front of it: pixels a front part owns solidly
## (or the removed head) within `reach` px of the part, and inside `fill`. A pixel takes
## the tone of the part at its nearest pixel that is not on the part's very edge (the
## edge often holds a neighbour's dark outline): the median of the part's colours round
## that pixel; then the tones are blended into each other. Returns the number of pixels
## added.
static func _extend(out: PackedByteArray, px: PackedByteArray, mine: PackedByteArray, owner: PackedInt32Array,
		k: int, head: int, reach: float, fill: PackedByteArray, w: int, h: int) -> int:
	var n := w * h
	# Sources: the part's solid pixels at least 2 px inside it, if it is thick enough.
	var other := PackedByteArray()
	other.resize(n)
	for i in n:
		other[i] = 1 - mine[i]
	var inner := Grid.distance(Grid.nearest(other, w, h), w)
	var source := PackedByteArray()
	source.resize(n)
	var any := false
	for i in n:
		source[i] = 1 if (mine[i] != 0 and inner[i] >= 2.5 and px[i * 4 + 3] >= 250) else 0
		any = any or source[i] != 0
	var near_any := Grid.nearest(mine, w, h)
	var near_src := Grid.nearest(source, w, h) if any else near_any
	var to_mine := Grid.distance(near_any, w)
	var added := PackedInt32Array()
	var is_added := PackedByteArray()
	is_added.resize(n)
	is_added.fill(0)
	var tone := {}
	for i in n:
		var o := owner[i]
		if o <= k or mine[i] != 0:
			continue
		# Under a front part that is solid here, or where the sheet's head was.
		if o != head and px[i * 4 + 3] < 255:
			continue
		if to_mine[i] > reach and (fill.is_empty() or fill[i] == 0):
			continue
		var s := near_src[i]
		var inside := true
		# A far source would smear a wrong colour: take the nearest pixel of the part
		# when the inner source is much further away than the part itself.
		if s < 0 or Vector2(s % w - i % w, s / w - i / w).length() > to_mine[i] + 6.0:
			s = near_any[i]
			inside = false
		if s < 0:
			continue
		# The tone there: the median of the part's colours round the source pixel, so a
		# highlight or a line on the edge does not streak across the extension.
		var key := s if inside else -s - 1
		if not tone.has(key):
			tone[key] = _median(px, source if inside else mine, s, w, h, 4)
		var col: Array = tone[key]
		out[i * 4] = col[0]
		out[i * 4 + 1] = col[1]
		out[i * 4 + 2] = col[2]
		out[i * 4 + 3] = 255
		added.append(i)
		is_added[i] = 1
	# Blend the tones into each other (extension pixels only).
	for pass_i in 4:
		var prev := out.duplicate()
		for i in added:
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
					if is_added[q] != 0:
						r += prev[q * 4]
						g += prev[q * 4 + 1]
						b += prev[q * 4 + 2]
						cnt += 1
			if cnt > 0:
				out[i * 4] = r / cnt
				out[i * 4 + 1] = g / cnt
				out[i * 4 + 2] = b / cnt
	return added.size()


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
