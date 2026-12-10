extends RefCounted
## Measurements of the exported part rigs (art/characters/<id>/rig.json + atlases), the
## way scripts/player/sprite_visual.gd places the parts when it shows a frame of the
## table (no weapon arm, no recovery blend): part i of frame f has its pivot at
## frames[f][i][0..1] world units from the feet origin, turned by frames[f][i][2] and
## scaled by frames[f][i][3]; a texel p of its rect lands on
##     pos + ((p + 0.5 - pivot) * scale).rotated(rot) / density.
## Used by tools/sprites/rig_scan.gd (look-dev numbers) and tests/rig_quality_test.gd.
## Only opaque texels count (alpha >= ALPHA): the soft rim and the clear border are left
## out, as a reader of the picture would.

const ART := "res://art/characters/"
const ALPHA := 0.5
## Limb parts and the parent whose far joint ("tip") their pivot sits on.
const JOINTS := {"n_fore": "n_upper", "f_fore": "f_upper", "n_boot": "n_thigh", "f_boot": "f_thigh"}
## Animations the feet stand on the floor in, every frame (base and "_shoot" stances).
## The lying and sitting ones (down, down_wall, getup) rest on the floor too, on
## whatever part is lowest.
const GROUNDED := ["idle", "run_start", "land", "crouch", "dash", "dash_start", "dash_end", "victory",
		"crouch_slash", "down", "down_wall", "getup", "slash1", "slash2", "slash3", "slash_dash",
		"idle_shoot", "run_start_shoot", "land_shoot", "crouch_shoot", "dash_shoot", "dash_start_shoot",
		"dash_end_shoot"]
## Frames of these animations stand on the floor only where a foot is planted: run
## (feet in flight phases lift the lowest point), warp_in (the beam lands on the last
## frames).
const SOMETIMES_GROUNDED := {"run": true, "run_shoot": true, "warp_in": true}


static func rig(id: String) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(ART + id + "/rig.json"))


static func atlas(id: String, entry: Dictionary) -> Image:
	var img := Image.load_from_file(ProjectSettings.globalize_path(ART + id + "/" + String(entry.atlas)))
	img.convert(Image.FORMAT_RGBA8)
	return img


## Opaque texels of every part of a rig entry, in the part rect's texel coordinates:
## [{name, layer, attach, all: PackedVector2Array of texel centres, edge: the ones with a
## clear neighbour (enough for extents)}].
static func part_texels(entry: Dictionary, img: Image) -> Array:
	var out := []
	for p in entry.parts:
		var r := Rect2i(int(p.rect[0]), int(p.rect[1]), int(p.rect[2]), int(p.rect[3]))
		var all := PackedVector2Array()
		var edge := PackedVector2Array()
		for y in r.size.y:
			for x in r.size.x:
				if img.get_pixel(r.position.x + x, r.position.y + y).a < ALPHA:
					continue
				var c := Vector2(x + 0.5, y + 0.5)
				all.append(c)
				var inside := true
				for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					var q: Vector2i = Vector2i(x, y) + d
					if q.x < 0 or q.y < 0 or q.x >= r.size.x or q.y >= r.size.y \
							or img.get_pixel(r.position.x + q.x, r.position.y + q.y).a < ALPHA:
						inside = false
						break
				if not inside:
					edge.append(c)
		out.append({"name": String(p.name), "layer": String(p.layer), "attach": String(p.get("attach", p.name)),
				"all": all, "edge": edge})
	return out


## Transform of part i in frame f: texel (rect coordinates) -> world units.
static func part_xform(entry: Dictionary, i: int, f: int) -> Transform2D:
	var e: Array = entry.frames[f][i]
	var p: Dictionary = entry.parts[i]
	var k := float(entry.density)
	var sc := float(e[3]) / k
	var piv := Vector2(p.pivot[0], p.pivot[1])
	return Transform2D(float(e[2]), Vector2(e[0], e[1])) * Transform2D(0.0, Vector2(sc, sc), 0.0, -piv * sc)


## Parts shown when the frame is drawn from its table (the weapon-only parts are not).
static func shown(texels: Array, i: int) -> bool:
	return texels[i].layer != "weapon"


## World box of the shown parts of frame f (edge texels, +- half a texel).
static func frame_box(entry: Dictionary, texels: Array, f: int, only := []) -> Rect2:
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	var k := float(entry.density)
	for i in texels.size():
		if not shown(texels, i) or (not only.is_empty() and not only.has(texels[i].name)):
			continue
		var xf := part_xform(entry, i, f)
		var half := 0.5 * float(entry.frames[f][i][3]) / k
		for c in texels[i].edge:
			var w: Vector2 = xf * c
			lo = Vector2(minf(lo.x, w.x - half), minf(lo.y, w.y - half))
			hi = Vector2(maxf(hi.x, w.x + half), maxf(hi.y, w.y + half))
	if hi.x < lo.x:
		return Rect2()
	return Rect2(lo, hi - lo)


## Lowest drawn point of frame f (world y, + = below the floor) and the part it is on.
static func lowest(entry: Dictionary, texels: Array, f: int) -> Array:
	var best := -INF
	var who := ""
	var k := float(entry.density)
	for i in texels.size():
		if not shown(texels, i):
			continue
		var xf := part_xform(entry, i, f)
		var half := 0.5 * float(entry.frames[f][i][3]) / k
		for c in texels[i].edge:
			var y: float = (xf * c).y + half
			if y > best:
				best = y
				who = texels[i].name
	return [best, who]


## Lowest point of each part in frame f: {name: y}.
static func part_lows(entry: Dictionary, texels: Array, f: int) -> Dictionary:
	var out := {}
	var k := float(entry.density)
	for i in texels.size():
		if not shown(texels, i):
			continue
		var xf := part_xform(entry, i, f)
		var half := 0.5 * float(entry.frames[f][i][3]) / k
		var best := -INF
		for c in texels[i].edge:
			best = maxf(best, (xf * c).y + half)
		out[texels[i].name] = best
	return out


## Gap at the limb joints of frame f: {child: distance in world units between the
## child's pivot and its parent's far joint (tip)}, for the limbs whose parent has one.
static func joint_gaps(entry: Dictionary, f: int) -> Dictionary:
	var index := {}
	for i in entry.parts.size():
		index[String(entry.parts[i].name)] = i
	var out := {}
	for child in JOINTS:
		var parent: String = JOINTS[child]
		if not (index.has(child) and index.has(parent)):
			continue
		var pp: Dictionary = entry.parts[index[parent]]
		if not pp.has("tip"):
			continue
		var tip: Vector2 = part_xform(entry, index[parent], f) * (Vector2(pp.tip[0], pp.tip[1]))
		var e: Array = entry.frames[f][index[child]]
		out[child] = tip.distance_to(Vector2(e[0], e[1]))
	return out


## Every animation's frames with whether they rest on the floor: [[anim, i, frame, grounded]].
static func frames_of(rig_data: Dictionary) -> Array:
	var out := []
	for name in rig_data.anims:
		var a: Dictionary = rig_data.anims[name]
		for i in a.frames.size():
			out.append([String(name), i, int(a.frames[i]), GROUNDED.has(name)])
	return out
