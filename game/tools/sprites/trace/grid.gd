extends RefCounted
## Pixel grid helpers of the sheet tracer (tools/sprites/trace/): masks are
## PackedByteArray of w * h cells (0 / 1), row by row.


## For every cell the index of the nearest set cell of `mask` (-1 when the mask is
## empty). Two-pass vector propagation (8SSEDT): exact for all practical purposes.
static func nearest(mask: PackedByteArray, w: int, h: int) -> PackedInt32Array:
	var n := w * h
	var far := 1 << 14
	var sx := PackedInt32Array()
	var sy := PackedInt32Array()
	sx.resize(n)
	sy.resize(n)
	for i in n:
		if mask[i] != 0:
			sx[i] = i % w
			sy[i] = i / w
		else:
			sx[i] = far
			sy[i] = far
	var offs_a := [Vector2i(-1, 0), Vector2i(0, -1), Vector2i(-1, -1), Vector2i(1, -1)]
	var offs_b := [Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(-1, 1)]
	for pass_i in 2:
		var offs: Array = offs_a if pass_i == 0 else offs_b
		var back: Vector2i = Vector2i(1, 0) if pass_i == 0 else Vector2i(-1, 0)
		var y := 0 if pass_i == 0 else h - 1
		while y >= 0 and y < h:
			var x := 0 if pass_i == 0 else w - 1
			while x >= 0 and x < w:
				var i := y * w + x
				var bx := sx[i]
				var by := sy[i]
				var bd := (bx - x) * (bx - x) + (by - y) * (by - y)
				for o in offs:
					var qx: int = x + o.x
					var qy: int = y + o.y
					if qx < 0 or qy < 0 or qx >= w or qy >= h:
						continue
					var q := qy * w + qx
					var cx := sx[q]
					if cx == far:
						continue
					var cy := sy[q]
					var d := (cx - x) * (cx - x) + (cy - y) * (cy - y)
					if d < bd:
						bd = d
						bx = cx
						by = cy
				sx[i] = bx
				sy[i] = by
				x += 1 if pass_i == 0 else -1
			# Sweep the row back so sources also spread against the scan direction.
			x = w - 1 if pass_i == 0 else 0
			while x >= 0 and x < w:
				var qx: int = x + back.x
				if qx >= 0 and qx < w:
					var i := y * w + x
					var q := y * w + qx
					var cx := sx[q]
					if cx != far:
						var cy := sy[q]
						var d := (cx - x) * (cx - x) + (cy - y) * (cy - y)
						var bx := sx[i]
						var by := sy[i]
						if d < (bx - x) * (bx - x) + (by - y) * (by - y):
							sx[i] = cx
							sy[i] = cy
				x += -1 if pass_i == 0 else 1
			y += 1 if pass_i == 0 else -1
	var out := PackedInt32Array()
	out.resize(n)
	for i in n:
		out[i] = -1 if sx[i] == far else sy[i] * w + sx[i]
	return out


## Distance of every cell to the nearest set cell (from nearest()); INF-like 1e6 when
## the mask is empty.
static func distance(near: PackedInt32Array, w: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(near.size())
	for i in near.size():
		var s := near[i]
		if s < 0:
			out[i] = 1e6
		else:
			var dx := (s % w) - (i % w)
			var dy := (s / w) - (i / w)
			out[i] = sqrt(float(dx * dx + dy * dy))
	return out


## Cells reachable from `seeds` (cell indices) through cells where `open` is set
## (4-connected, or 8-connected with `diagonal`).
static func flood(open: PackedByteArray, w: int, h: int, seeds: PackedInt32Array, diagonal := false) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(w * h)
	out.fill(0)
	var stack := PackedInt32Array()
	for s in seeds:
		if open[s] != 0 and out[s] == 0:
			out[s] = 1
			stack.append(s)
	while not stack.is_empty():
		var i := stack[stack.size() - 1]
		stack.remove_at(stack.size() - 1)
		var x := i % w
		var y := i / w
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				if (dx == 0 and dy == 0) or (not diagonal and dx != 0 and dy != 0):
					continue
				var qx := x + dx
				var qy := y + dy
				if qx < 0 or qy < 0 or qx >= w or qy >= h:
					continue
				var q := qy * w + qx
				if open[q] != 0 and out[q] == 0:
					out[q] = 1
					stack.append(q)
	return out


## Indices of the cells on the edge of the grid.
static func border(w: int, h: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	for x in w:
		out.append(x)
		out.append((h - 1) * w + x)
	for y in h:
		out.append(y * w)
		out.append(y * w + w - 1)
	return out


## Connected components of `mask`: {"label": PackedInt32Array (-1 = unset), "size": [..]}.
static func components(mask: PackedByteArray, w: int, h: int, diagonal := true) -> Dictionary:
	var label := PackedInt32Array()
	label.resize(w * h)
	label.fill(-1)
	var sizes := []
	var stack := PackedInt32Array()
	for start in w * h:
		if mask[start] == 0 or label[start] >= 0:
			continue
		var id := sizes.size()
		var count := 0
		label[start] = id
		stack.append(start)
		while not stack.is_empty():
			var i := stack[stack.size() - 1]
			stack.remove_at(stack.size() - 1)
			count += 1
			var x := i % w
			var y := i / w
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					if (dx == 0 and dy == 0) or (not diagonal and dx != 0 and dy != 0):
						continue
					var qx := x + dx
					var qy := y + dy
					if qx < 0 or qy < 0 or qx >= w or qy >= h:
						continue
					var q := qy * w + qx
					if mask[q] != 0 and label[q] < 0:
						label[q] = id
						stack.append(q)
		sizes.append(count)
	return {"label": label, "size": sizes}


## Mask of the polygon's inside (pixel centres), `pts` as [[x, y], ...] or Vector2s.
static func polygon(pts: Array, w: int, h: int) -> PackedByteArray:
	var pv := PackedVector2Array()
	for p in pts:
		pv.append(p if typeof(p) == TYPE_VECTOR2 else Vector2(p[0], p[1]))
	var out := PackedByteArray()
	out.resize(w * h)
	out.fill(0)
	if pv.size() < 3:
		return out
	var box := Rect2(pv[0], Vector2.ZERO)
	for p in pv:
		box = box.expand(p)
	var x0 := maxi(int(floor(box.position.x)), 0)
	var y0 := maxi(int(floor(box.position.y)), 0)
	var x1 := mini(int(ceil(box.end.x)), w - 1)
	var y1 := mini(int(ceil(box.end.y)), h - 1)
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			if Geometry2D.is_point_in_polygon(Vector2(x + 0.5, y + 0.5), pv):
				out[y * w + x] = 1
	return out
