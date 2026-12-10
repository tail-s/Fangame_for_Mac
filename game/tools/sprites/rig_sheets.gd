extends SceneTree
## Contact sheets of the part rigs drawn by the game itself: every frame of every
## animation of IX (six armors), SABLE and ECHO posed by scripts/player/sprite_visual.gd
## in the real renderer (an off-screen SubViewport), at the target's native scale
## (7.66 px per world unit: the MacBook Air 13" fullscreen view), with the floor line
## (red, y = 0) and the body's collision box (green; the crouch box in cyan for the
## crouching animations) drawn over each cell.
##   godot --path game -s res://tools/sprites/rig_sheets.gd -- --out=/abs/dir
##       [--only=ix:defense,sable] [--anims=crouch,down] [--scale=7.66] [--armed]
## Needs a window (the renderer): run it windowed with game/override.cfg keeping the
## window small and unfocused (see refs/DESIGN.md). Writes per animation
##   <id>_<variant>_<anim>.png   the frames side by side at native scale
## and per variant <id>_<variant>.png, every animation one row at half scale, plus
## <id>_<variant>_floor.txt: per frame the lowest drawn row against the floor (world
## units, + = below the floor), measured on the rendered pixels.
## --armed also draws the "_shoot" stances with the weapon arm out (aim level).

const SpriteVisual = preload("res://scripts/player/sprite_visual.gd")
const PreviewPuppet = preload("res://scripts/player/preview_puppet.gd")
const ArmorData = preload("res://scripts/armor/armor_data.gd")

## Cell in world units round the feet origin: x from -CELL_L to CELL_R, y from -CELL_UP
## to CELL_DOWN.
const CELL_L := 34.0
const CELL_R := 38.0
const CELL_UP := 58.0
const CELL_DOWN := 6.0
## Player collision boxes (scripts/player/player.gd BODY_SIZE and the crouch box).
const BODY := Vector2(12, 26)
const CROUCH := Vector2(8, 14)
const CROUCHING := ["crouch", "crouch_shoot", "crouch_slash"]
const BG := Color("1c2a48")

var _out := ""
var _scale := 7.66
var _only := []
var _anims_only := []
var _armed := false


func _init() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6)
		elif a.begins_with("--only="):
			_only = Array(a.substr(7).split(","))
		elif a.begins_with("--anims="):
			_anims_only = Array(a.substr(8).split(","))
		elif a.begins_with("--scale="):
			_scale = float(a.substr(8))
		elif a == "--armed":
			_armed = true
	if _out == "":
		push_error("--out=/abs/dir is required")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(_out)
	_run.call_deferred()


func _wanted(id: String, v: String) -> bool:
	if _only.is_empty():
		return true
	return _only.has(id) or _only.has("%s:%s" % [id, v])


func _run() -> void:
	var t0 := Time.get_ticks_msec()
	for id in ["ix", "sable", "echo"]:
		var rig: Dictionary = SpriteVisual.rig(id)
		for v in rig.variants:
			if _wanted(id, String(v)):
				await _sheet(id, String(v), rig)
	print("rig sheets written to %s in %d ms" % [_out, Time.get_ticks_msec() - t0])
	quit(0)


## Animations in frame order.
static func anim_order(rig: Dictionary) -> Array:
	var names: Array = rig.anims.keys()
	names.sort_custom(func(a, b): return int(rig.anims[a].frames[0]) < int(rig.anims[b].frames[0]))
	return names


func _sheet(id: String, v: String, rig: Dictionary) -> void:
	var cell := Vector2i(int(round((CELL_L + CELL_R) * _scale)), int(round((CELL_UP + CELL_DOWN) * _scale)))
	var origin := Vector2(CELL_L, CELL_UP) * _scale
	var vp := SubViewport.new()
	vp.size = cell
	vp.transparent_bg = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var pup := PreviewPuppet.new()
	pup.shoot_pose_timer = 0.0
	var vis = SpriteVisual.new()
	vis.player = pup
	vis.character = id
	if id == "ix":
		vis.part_armor = ArmorData.set_loadout(v)
	vis.position = origin
	vis.scale = Vector2(_scale, _scale)
	vp.add_child(vis)
	vis.set_process(false)
	await process_frame
	var rows := []
	var floor_txt := PackedStringArray()
	floor_txt.append("# %s %s: anim frame_index rig_frame lowest_row_below_floor(units) top(units) left right" % [id, v])
	var names := anim_order(rig)
	var passes := [false]
	if _armed:
		passes.append(true)
	for armed in passes:
		for name in names:
			if not _anims_only.is_empty() and not _anims_only.has(name):
				continue
			if armed and not String(name).ends_with("_shoot"):
				continue
			var a: Dictionary = rig.anims[name]
			var n: int = a.frames.size()
			var strip := Image.create(cell.x * n, cell.y, false, Image.FORMAT_RGBA8)
			strip.fill(BG)
			for i in n:
				pup.shoot_pose_timer = 0.5 if armed else 0.0
				vis.anim = name
				vis._anim_t = (i + 0.5) / float(a.fps)
				vis._progress = -1.0
				vis._blend_len = 0.0
				vis._apply()
				RenderingServer.force_draw(false)
				var img: Image = vp.get_texture().get_image()
				img.convert(Image.FORMAT_RGBA8)
				var box := _opaque_box(img)
				if box.size.x > 0:
					floor_txt.append("%s%s %d %d %.3f %.3f %.3f %.3f" % [name, "+arm" if armed else "", i, vis.frame,
							(box.end.y - origin.y) / _scale, (box.position.y - origin.y) / _scale,
							(box.position.x - origin.x) / _scale, (box.end.x - origin.x) / _scale])
				var cellimg := Image.create(cell.x, cell.y, false, Image.FORMAT_RGBA8)
				cellimg.fill(BG)
				cellimg.blend_rect(img, Rect2i(Vector2i.ZERO, cell), Vector2i.ZERO)
				_marks(cellimg, origin, CROUCHING.has(name))
				strip.blit_rect(cellimg, Rect2i(Vector2i.ZERO, cell), Vector2i(i * cell.x, 0))
			strip.save_png(_out.path_join("%s_%s_%s%s.png" % [id, v, name, "_armed" if armed else ""]))
			rows.append(strip)
	vp.queue_free()
	var f := FileAccess.open(_out.path_join("%s_%s_floor.txt" % [id, v]), FileAccess.WRITE)
	f.store_string("\n".join(floor_txt) + "\n")
	f.close()
	# Overview: every strip one row, at half scale.
	var widest := 0
	for r in rows:
		widest = maxi(widest, (r as Image).get_width())
	var half := Vector2i(cell.x / 2, cell.y / 2)
	var over := Image.create(maxi(widest / 2, 1), maxi(half.y * rows.size(), 1), false, Image.FORMAT_RGBA8)
	over.fill(BG)
	for k in rows.size():
		var r: Image = (rows[k] as Image).duplicate()
		r.resize(r.get_width() / 2, half.y, Image.INTERPOLATE_BILINEAR)
		over.blit_rect(r, Rect2i(Vector2i.ZERO, r.get_size()), Vector2i(0, k * half.y))
	over.save_png(_out.path_join("%s_%s.png" % [id, v]))
	print("%s %s: %d strips" % [id, v, rows.size()])


## Box of the pixels the figure covers (alpha > 0.5).
static func _opaque_box(img: Image) -> Rect2i:
	# Inside the box of every covered pixel, the outermost rows and columns with a pixel
	# over half covered (scanning in from each side stops at the first one).
	var used := img.get_used_rect()
	if used.size.x <= 0:
		return Rect2i()
	var top := -1
	var bottom := -1
	var left := -1
	var right := -1
	for y in range(used.position.y, used.end.y):
		if _row_hit(img, y, used):
			top = y
			break
	if top < 0:
		return Rect2i()
	for y in range(used.end.y - 1, top - 1, -1):
		if _row_hit(img, y, used):
			bottom = y
			break
	for x in range(used.position.x, used.end.x):
		if _col_hit(img, x, used):
			left = x
			break
	for x in range(used.end.x - 1, left - 1, -1):
		if _col_hit(img, x, used):
			right = x
			break
	return Rect2i(left, top, right - left + 1, bottom - top + 1)


static func _row_hit(img: Image, y: int, used: Rect2i) -> bool:
	for x in range(used.position.x, used.end.x):
		if img.get_pixel(x, y).a > 0.5:
			return true
	return false


static func _col_hit(img: Image, x: int, used: Rect2i) -> bool:
	for y in range(used.position.y, used.end.y):
		if img.get_pixel(x, y).a > 0.5:
			return true
	return false


## Floor line and collision box over a cell.
func _marks(img: Image, origin: Vector2, crouching: bool) -> void:
	var fy := int(round(origin.y))
	for x in img.get_width():
		img.set_pixel(x, fy, Color(1, 0.2, 0.2))
	var boxes := [[BODY, Color(0.3, 1, 0.4, 0.8)]]
	if crouching:
		boxes.append([CROUCH, Color(0.3, 0.9, 1, 0.9)])
	for b in boxes:
		var size: Vector2 = b[0] * _scale
		var r := Rect2(origin + Vector2(-size.x / 2.0, -size.y), size)
		var col: Color = b[1]
		for x in range(int(r.position.x), int(r.end.x)):
			for y in [int(r.position.y), int(r.end.y) - 1]:
				img.set_pixel(x, y, img.get_pixel(x, y).lerp(col, col.a))
		for y in range(int(r.position.y), int(r.end.y)):
			for x in [int(r.position.x), int(r.end.x) - 1]:
				img.set_pixel(x, y, img.get_pixel(x, y).lerp(col, col.a))
