extends SceneTree
## Exports the part rigs of IX, SABLE and ECHO into res://art/characters/<id>/:
##   rig.json             the parts of every variant and where each sits in each frame
##   parts_<variant>.png  the variant's parts, each cropped to its opaque box
##   <strip>.png          small frame strips (ECHO's crawler form)
## The game (scripts/player/sprite_visual.gd) poses one Sprite2D per part from these
## at run time, so the art can be any density: nothing here bakes animation frames.
##   godot --headless --path game -s res://tools/export_rigs.gd
##   ... -- --only=sable,echo   some characters only
##   ... -- --out=/abs/dir      write somewhere else (look-dev)
##   ... -- --art=/abs/dir      read the drawings from there instead of tools/sprites/art/
##                              (drawings not in the repo yet; use with --only and --out)
##   ... -- --art-<id>=/abs/dir read one character's drawings from there (beats --art),
##                              e.g. --art-ix=/abs/dir
##   ... -- --preview=/abs/dir  also composes contact sheets from the exported data
##                              (every frame, and the weapon arm at eight angles)
##   ... -- --rigid-arm=upright|pose  Ranger's rigid rifle arm while shooting (see
##                              ix_cutout_model.gd rigid_follow_pose; default upright)
## Run `godot --headless --path game --import` afterwards so the new atlases load.
##
## Art sources of the shipped rigs (all in tools/sprites/art/, the default):
##   SABLE, ECHO  their density-6 drawings (tools/build_figures.gd)
##   IX           the six HD armor drawings traced from the design sheet, about 6.8 to
##                8.4 texels per unit, with IX's own heads
##                (tools/sprites/trace/build_ix.gd, heads by tools/sprites/figures/ix_head.gd)
## A drawing without head texels is refused (nothing is written for that character):
## the HUD badge and the figure would lose their face.
## To compare with phase 15's 2x IX drawings (commit 60af2a7, single drawing + polygons),
## pull them out of git and export them somewhere else:
##     d=/abs/scratch/ix2x; mkdir -p $d
##     for a in neutral brave boost defense ranger ultimate; do for e in json png; do
##       git show 60af2a7:game/tools/sprites/art/ix_$a.$e > $d/ix_$a.$e; done; done
##     godot --headless --path game -s res://tools/export_rigs.gd -- --only=ix --art-ix=$d --out=/abs/dir
##
## rig.json, format 1:
##   variants, layers, layer_slot, anims {name: {frames, fps, loop}}, frame_count
##   weapon            "buster" / "saber" / "pistol": what the near arm holds out
##   rigs.<variant>:
##     atlas, density  atlas file and its texels per world unit
##     parts           draw order, back to front: {name, layer, rect [x, y, w, h] in the
##                     atlas, pivot [x, y] from the rect's top-left}. The rect is the
##                     opaque box plus a clear rim of RIM texels (soft edges when
##                     turned and filtered).
##                     Layer "weapon" parts only show with the weapon arm.
##     frames          per frame, per part (same order): [x, y, rot, scale], the pivot's
##                     position in world units from the feet origin (facing right, y
##                     down), rotation in radians, scale factor
##     shoulder        per frame: near shoulder [x, y]
##     muzzle          per frame: where a shot leaves when the weapon arm shows (no
##                     weapon arm: where the frame itself carries the weapon's tip)
##     arm             the weapon arm at aim angle 0: {parts: [{name, x, y, rot}] from the
##                     shoulder, drawn in this order in place of the near arm and turned
##                     rigidly about the shoulder; keep: near-arm parts left as the
##                     frame posed them; tip: [x, y] of the muzzle / blade point}.
##                     IX Ranger (arms rigid with the torso) gets its near arm and rifle
##                     as drawn, torso upright, like the old buster sprite; null only
##                     with --rigid-arm=pose (nothing re-posed).
##     head.rect       atlas crop for the HUD face badge (only head texels inside)
##   extras.<name>     {file, cell, origin, frames, density}: frame strips

const CutoutModel = preload("res://tools/sprites/cutout_model.gd")

const OUT_DIR := "res://art/characters"
## Clear texels kept round every part's opaque box inside its rect, and between the
## rects in the atlas (so opaque texels of two parts are at least 6 apart and linear
## filtering never reaches a neighbour).
const RIM := 2
const GAP := 2
## Arms rigid with the torso (IX Ranger and its rifle) while shooting: false shows the
## frame sheets' upright rifle arm at the shoulder, so shots leave the drawn barrel
## where they always did; true leaves the rifle as each frame poses it (no weapon arm)
## and moves the muzzle table with it, which shifts Ranger's shot lines by up to 9
## units: a gameplay change to decide first.
const RIGID_ARM_FOLLOWS_POSE := false
## Decimals kept in rig.json: positions (world units), angles (radians), scales.
const POS_STEP := 0.0001
const ROT_STEP := 0.00001
const SCALE_STEP := 0.001

var _out := ""
var _art := ""
var _preview := ""
var _rigid_follow_pose := RIGID_ARM_FOLLOWS_POSE


func _init() -> void:
	var only := []
	# Per-character art directories (--art-<id>=).
	var art_for := {}
	_out = ProjectSettings.globalize_path(OUT_DIR)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = Array(a.substr(7).split(","))
		elif a.begins_with("--out="):
			_out = a.substr(6)
		elif a.begins_with("--art-") and a.contains("="):
			var eq := a.find("=")
			art_for[a.substr(6, eq - 6)] = a.substr(eq + 1)
		elif a.begins_with("--art="):
			_art = a.substr(6)
		elif a.begins_with("--preview="):
			_preview = a.substr(10)
		elif a.begins_with("--rigid-arm="):
			_rigid_follow_pose = a.substr(12) == "pose"
	var t0 := Time.get_ticks_msec()
	var models := {
		"ix": preload("res://tools/sprites/ix_cutout_model.gd").new(),
		"sable": preload("res://tools/sprites/sable_cutout_model.gd").new(),
		"echo": preload("res://tools/sprites/echo_cutout_model.gd").new(),
	}
	for id in art_for:
		if not models.has(id):
			push_error("--art-%s: no such character (%s)" % [id, ", ".join(models.keys())])
	var n := 0
	var failed := 0
	for id in models:
		if only.is_empty() or only.has(id):
			if art_for.has(id):
				models[id].art_dir = art_for[id]
			elif _art != "":
				models[id].art_dir = _art
			if "rigid_follow_pose" in models[id]:
				models[id].rigid_follow_pose = _rigid_follow_pose
			if _export(id, models[id]):
				n += 1
			else:
				failed += 1
	print("exported %d rigs in %d ms%s" % [n, Time.get_ticks_msec() - t0,
			"" if failed == 0 else ", %d refused (see the errors)" % failed])
	quit(1 if failed > 0 else 0)


## Writes one character's rig. Returns false (and writes nothing) when a variant's
## drawing has no head texels: the HUD badge and the figure would lose their face.
func _export(id: String, model) -> bool:
	for v in model.VARIANTS:
		var head: Dictionary = model._cutout(v).parts.get("head", {})
		var img: Image = head.get("img")
		if img == null or img.get_used_rect().size.x <= 0:
			push_error("%s %s: %s has no head (rebuild the drawing with its head, see the header)"
					% [id, v, model.art_path(model._art_name(v) + ".json")])
			return false
	var dir := _out.path_join(id)
	DirAccess.make_dir_recursive_absolute(dir)
	var consts: Dictionary = model.get_script().get_script_constant_map()
	var built := CutoutModel.poses(consts)
	var frames: Array = built.frames
	var anims := {}
	for name in built.anims:
		var a: Dictionary = built.anims[name]
		anims[name] = {"frames": a.frames, "fps": a.fps, "loop": a.loop}
	var layers: Array = Array(model.LAYERS).duplicate()
	var layer_slot: Dictionary = (model.LAYER_SLOT as Dictionary).duplicate()
	var rigs := {}
	var atlases := {}
	for v in model.VARIANTS:
		var out := _export_variant(model, v, frames, built.anims.idle.frames)
		atlases[v] = out.atlas
		rigs[v] = out.rig
		out.atlas.save_png(dir.path_join(out.rig.atlas))
		if out.has_weapon_parts and not layers.has("weapon"):
			layers.append("weapon")
			layer_slot["weapon"] = "arm"
		print("%s %s: %d parts, atlas %dx%d at %.2f texels per unit" % [id, v, out.rig.parts.size(),
				out.atlas.get_width(), out.atlas.get_height(), out.rig.density])
	var extras := {}
	for s in model.strips():
		(s.img as Image).save_png(dir.path_join(s.name + ".png"))
		extras[s.name] = {"file": s.name + ".png", "cell": [s.cell.x, s.cell.y], "origin": [s.origin.x, s.origin.y],
				"frames": s.frames, "density": s.density}
	var f := FileAccess.open(dir.path_join("rig.json"), FileAccess.WRITE)
	f.store_string(_rig_json(model, anims, layers, layer_slot, frames.size(), rigs, extras))
	f.close()
	if _preview != "":
		DirAccess.make_dir_recursive_absolute(_preview)
		for v in rigs:
			_contact_sheet(id, v, rigs[v], atlases[v], model)
	return true


## One variant: crops its parts into an atlas and lists every part's transform in
## every frame. Returns {rig: the rigs.<variant> entry, atlas: Image, has_weapon_parts}.
func _export_variant(model, v: String, frames: Array, idle_frames: Array) -> Dictionary:
	var c = model._cutout(v)
	var k: float = model.density(v)
	var s: float = model.pose_scale()
	# Part images in draw order: the drawing's parts, then the weapon-only parts.
	var entries := []
	for pl in model.rig_parts(v):
		var p: Dictionary = c.parts[pl[0]]
		entries.append({"name": pl[0], "layer": pl[1], "img": p.img, "pivot": p.pivot, "weapon": false})
	var has_weapon_parts := false
	for ex in model.extra_parts(v):
		entries.append({"name": ex.name, "layer": "weapon", "img": ex.img, "pivot": ex.pivot, "weapon": true})
		has_weapon_parts = true
	# Crop boxes: the opaque box plus the rim; the head's cell also holds the HUD window.
	var face: Rect2i = model.face_rect(v)
	var kept := []
	var cells := []
	for e in entries:
		var used: Rect2i = (e.img as Image).get_used_rect()
		if used.size.x <= 0 or used.size.y <= 0:
			continue
		e["box"] = used.grow(RIM)
		e["cell"] = e.box.merge(face) if e.name == "head" else e.box
		kept.append(e)
		cells.append(e.cell.size)
	var packed := _pack(cells)
	var atlas := Image.create(packed.size.x, packed.size.y, false, Image.FORMAT_RGBA8)
	atlas.fill(Color(0, 0, 0, 0))
	var parts := []
	var head := {}
	for i in kept.size():
		var e: Dictionary = kept[i]
		var at: Vector2i = packed.at[i]
		_blit_clipped(atlas, e.img, e.cell, at)
		var rect_at: Vector2i = at + (e.box.position - e.cell.position)
		var pivot: Vector2 = e.pivot - Vector2(e.box.position)
		parts.append({"name": e.name, "layer": e.layer, "rect": [rect_at.x, rect_at.y, e.box.size.x, e.box.size.y],
				"pivot": [snappedf(pivot.x, 0.001), snappedf(pivot.y, 0.001)]})
		if e.name == "head":
			var face_at: Vector2i = at + (face.position - e.cell.position)
			head = {"rect": [face_at.x, face_at.y, face.size.x, face.size.y]}
	# Weapon arm at aim angle 0 (art texels from the shoulder -> world units).
	var names := {}
	for e in kept:
		names[e.name] = true
	var arm_src: Dictionary = model.arm_rig(v)
	var tip: Vector2 = model.weapon_tip(v) / k
	var arm = null
	var arm_pose := {}
	if not arm_src.is_empty():
		var arm_parts := []
		for ap in arm_src.parts:
			if not names.has(ap.name):
				continue
			var at: Vector2 = ap.at / k
			arm_parts.append({"name": ap.name, "x": snappedf(at.x, POS_STEP), "y": snappedf(at.y, POS_STEP),
					"rot": snappedf(ap.rot, ROT_STEP)})
			arm_pose[ap.name] = [at, ap.rot]
		var keep := []
		for name in arm_src.get("keep", []):
			if names.has(name):
				keep.append(name)
		arm = {"parts": arm_parts, "keep": keep, "tip": [snappedf(tip.x, POS_STEP), snappedf(tip.y, POS_STEP)]}
	# Per-frame transforms from the same placement maths the frame sheets were drawn with.
	var joints: Array = model.variant_joints(v, frames, idle_frames, Vector2.ZERO)
	var table := []
	var shoulder := []
	var muzzle := []
	for fi in frames.size():
		var j: Dictionary = joints[fi]
		var ja: Dictionary = model.art_joints(j, v)
		var sh: Vector2 = j.n_shoulder / s
		var row := []
		for e in kept:
			if e.weapon:
				# Weapon-only parts: where the arm pose puts them at aim angle 0.
				var pose: Array = arm_pose.get(e.name, [Vector2.ZERO, 0.0])
				var wp: Vector2 = sh + pose[0]
				row.append([snappedf(wp.x, POS_STEP), snappedf(wp.y, POS_STEP), snappedf(pose[1], ROT_STEP), 1.0])
				continue
			var xf: Array = model.part_xform(e.name, ja, v)
			var at: Vector2 = xf[0] / k
			row.append([snappedf(at.x, POS_STEP), snappedf(at.y, POS_STEP), snappedf(xf[1], ROT_STEP),
					snappedf(xf[2], SCALE_STEP)])
		table.append(row)
		shoulder.append([snappedf(sh.x, POS_STEP), snappedf(sh.y, POS_STEP)])
		var mz: Vector2 = sh + tip
		if arm == null:
			# Nothing re-posed: the shot leaves the weapon where the frame carries it.
			mz = model.weapon_tip_posed(v, ja) / k
		muzzle.append([snappedf(mz.x, POS_STEP), snappedf(mz.y, POS_STEP)])
	var rig := {"atlas": "parts_%s.png" % v, "density": k, "parts": parts, "frames": table, "shoulder": shoulder,
			"muzzle": muzzle, "arm": arm, "head": head}
	return {"rig": rig, "atlas": atlas, "has_weapon_parts": has_weapon_parts}


## Shelf packing: tallest first, GAP clear texels between cells and round the border.
## Returns {size: Vector2i, at: [Vector2i per input size]}.
func _pack(sizes: Array) -> Dictionary:
	var order := range(sizes.size())
	order.sort_custom(func(a: int, b: int) -> bool:
		return sizes[a].y > sizes[b].y if sizes[a].y != sizes[b].y else a < b)
	var area := 0
	var widest := 0
	for sz in sizes:
		area += (sz.x + GAP) * (sz.y + GAP)
		widest = maxi(widest, sz.x)
	var width := 32
	while width < widest + GAP * 2 or width * width < area * 1.15:
		width *= 2
	var at := []
	at.resize(sizes.size())
	var x := GAP
	var y := GAP
	var shelf := 0
	for i in order:
		var sz: Vector2i = sizes[i]
		if x + sz.x + GAP > width:
			x = GAP
			y += shelf + GAP
			shelf = 0
		at[i] = Vector2i(x, y)
		x += sz.x + GAP
		shelf = maxi(shelf, sz.y)
	return {"size": Vector2i(width, y + shelf + GAP), "at": at}


## Copies `rect` of `src` to `at` in `dst`; the parts of `rect` outside `src` stay clear.
func _blit_clipped(dst: Image, src: Image, rect: Rect2i, at: Vector2i) -> void:
	var inside := rect.intersection(Rect2i(Vector2i.ZERO, src.get_size()))
	if inside.size.x <= 0 or inside.size.y <= 0:
		return
	dst.blit_rect(src, inside, at + (inside.position - rect.position))


# --- rig.json -----------------------------------------------------------------------------

## rig.json text: one line per part, frame and animation, so diffs stay readable.
func _rig_json(model, anims: Dictionary, layers: Array, layer_slot: Dictionary, frame_count: int, rigs: Dictionary,
		extras: Dictionary) -> String:
	var out := PackedStringArray()
	out.append("{")
	out.append("\t\"format\": 1,")
	out.append("\t\"weapon\": %s," % JSON.stringify(model.weapon()))
	out.append("\t\"variants\": %s," % JSON.stringify(model.VARIANTS))
	out.append("\t\"layers\": %s," % JSON.stringify(layers))
	out.append("\t\"layer_slot\": %s," % JSON.stringify(layer_slot))
	out.append("\t\"anims\": {")
	var anim_names := anims.keys()
	for i in anim_names.size():
		out.append("\t\t%s: %s%s" % [JSON.stringify(anim_names[i]), JSON.stringify(anims[anim_names[i]]),
				"," if i < anim_names.size() - 1 else ""])
	out.append("\t},")
	out.append("\t\"frame_count\": %d," % frame_count)
	out.append("\t\"rigs\": {")
	var vs := rigs.keys()
	for vi in vs.size():
		var r: Dictionary = rigs[vs[vi]]
		out.append("\t\t%s: {" % JSON.stringify(vs[vi]))
		out.append("\t\t\t\"atlas\": %s," % JSON.stringify(r.atlas))
		out.append("\t\t\t\"density\": %s," % JSON.stringify(r.density))
		out.append("\t\t\t\"parts\": [")
		_rows(out, r.parts, "\t\t\t\t")
		out.append("\t\t\t],")
		out.append("\t\t\t\"frames\": [")
		_rows(out, r.frames, "\t\t\t\t")
		out.append("\t\t\t],")
		out.append("\t\t\t\"shoulder\": %s," % JSON.stringify(r.shoulder))
		out.append("\t\t\t\"muzzle\": %s," % JSON.stringify(r.muzzle))
		out.append("\t\t\t\"arm\": %s," % JSON.stringify(r.arm))
		out.append("\t\t\t\"head\": %s" % JSON.stringify(r.head))
		out.append("\t\t}%s" % ("," if vi < vs.size() - 1 else ""))
	out.append("\t},")
	out.append("\t\"extras\": %s" % JSON.stringify(extras))
	out.append("}")
	return "\n".join(out) + "\n"


func _rows(out: PackedStringArray, rows: Array, indent: String) -> void:
	for i in rows.size():
		out.append("%s%s%s" % [indent, JSON.stringify(rows[i]), "," if i < rows.size() - 1 else ""])


# --- look-dev -----------------------------------------------------------------------------

## Pixels per world unit of the contact sheets.
const PREVIEW_PX := 4.0
const PREVIEW_BG := Color("1c2a48")


## <id>_<variant>.png: every frame posed from the exported data (9 per row), then one
## row with the weapon arm at eight angles on the first idle frame.
func _contact_sheet(id: String, v: String, rig: Dictionary, atlas: Image, model) -> void:
	var cell := Vector2i(model.CELL_UNITS * PREVIEW_PX)
	var origin: Vector2 = model.ORIGIN_UNITS * PREVIEW_PX
	var nframes: int = rig.frames.size()
	var cols := 9
	var rows := int(ceil(nframes / float(cols)))
	var has_arm: bool = rig.arm != null
	var img := Image.create(cell.x * cols, cell.y * (rows + (1 if has_arm else 0)), false, Image.FORMAT_RGBA8)
	img.fill(PREVIEW_BG)
	for fi in nframes:
		_compose(img, Vector2(fi % cols, fi / cols) * Vector2(cell) + origin, rig, atlas, fi, false, 0.0)
	if has_arm:
		for i in 8:
			_compose(img, Vector2(i, rows) * Vector2(cell) + origin, rig, atlas, 0, true, TAU * i / 8.0)
	img.save_png(_preview.path_join("%s_%s.png" % [id, v]))


## Draws one frame of a rig entry into `dst` with the feet origin at `at` (pixels),
## the way the game does: parts back to front, the weapon arm (if `armed`) in place of
## the near arm, turned by `angle` about the shoulder.
func _compose(dst: Image, at: Vector2, rig: Dictionary, atlas: Image, frame: int, armed: bool, angle: float) -> void:
	var parts: Array = rig.parts
	var row: Array = rig.frames[frame]
	var arm = rig.arm
	armed = armed and arm != null
	var arm_at := {}
	var keep := []
	if arm != null:
		for ap in arm.parts:
			arm_at[ap.name] = ap
		keep = arm.keep
	var order := []
	var slot := -1
	for i in parts.size():
		var p: Dictionary = parts[i]
		if armed and arm_at.has(p.name):
			if slot < 0:
				slot = order.size()
			continue
		if p.layer == "weapon":
			continue
		if armed and p.layer == "near_arm" and not keep.has(p.name):
			continue
		order.append([i, Vector2(row[i][0], row[i][1]), float(row[i][2]), float(row[i][3])])
	if armed:
		var sh := Vector2(rig.shoulder[frame][0], rig.shoulder[frame][1])
		var index := {}
		for i in parts.size():
			index[parts[i].name] = i
		var posed := []
		for ap in arm.parts:
			posed.append([index[ap.name], sh + Vector2(ap.x, ap.y).rotated(angle), float(ap.rot) + angle, 1.0])
		for k in posed.size():
			order.insert(maxi(slot, 0) + k, posed[k])
	for o in order:
		var p: Dictionary = parts[o[0]]
		_draw_sprite(dst, at + o[1] * PREVIEW_PX, atlas, Rect2i(p.rect[0], p.rect[1], p.rect[2], p.rect[3]),
				Vector2(p.pivot[0], p.pivot[1]), o[2], o[3] * PREVIEW_PX / float(rig.density))


## Software sprite: `rect` of `atlas` with `pivot` on `at`, turned and scaled, sampled
## bilinearly and blended over `dst`.
func _draw_sprite(dst: Image, at: Vector2, atlas: Image, rect: Rect2i, pivot: Vector2, rot: float, scale: float) -> void:
	var box := Rect2(at, Vector2.ZERO)
	for corner in [Vector2.ZERO, Vector2(rect.size.x, 0), Vector2(0, rect.size.y), Vector2(rect.size)]:
		box = box.expand(at + (corner - pivot).rotated(rot) * scale)
	var cs := cos(-rot)
	var sn := sin(-rot)
	for y in range(maxi(int(floor(box.position.y)), 0), mini(int(ceil(box.end.y)) + 1, dst.get_height())):
		for x in range(maxi(int(floor(box.position.x)), 0), mini(int(ceil(box.end.x)) + 1, dst.get_width())):
			var d := (Vector2(x + 0.5, y + 0.5) - at) / scale
			var q := Vector2(d.x * cs - d.y * sn, d.x * sn + d.y * cs) + pivot - Vector2(0.5, 0.5)
			var x0 := int(floor(q.x))
			var y0 := int(floor(q.y))
			var fx := q.x - x0
			var fy := q.y - y0
			var acc := Vector3.ZERO
			var alpha := 0.0
			for t in [[0, 0, (1.0 - fx) * (1.0 - fy)], [1, 0, fx * (1.0 - fy)], [0, 1, (1.0 - fx) * fy], [1, 1, fx * fy]]:
				var sx: int = x0 + t[0]
				var sy: int = y0 + t[1]
				if sx < 0 or sy < 0 or sx >= rect.size.x or sy >= rect.size.y or t[2] <= 0.0:
					continue
				var c := atlas.get_pixel(rect.position.x + sx, rect.position.y + sy)
				acc += Vector3(c.r, c.g, c.b) * c.a * t[2]
				alpha += c.a * t[2]
			if alpha <= 0.003:
				continue
			var under := dst.get_pixel(x, y)
			var rgb := acc / alpha
			dst.set_pixel(x, y, Color(lerpf(under.r, rgb.x, alpha), lerpf(under.g, rgb.y, alpha),
					lerpf(under.b, rgb.z, alpha), maxf(under.a, alpha)))
