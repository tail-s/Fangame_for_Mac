extends Node2D
## Character visual. IX, SABLE and ECHO are part rigs: res://art/characters/<id>/
## holds rig.json and one parts_<variant>.png atlas per armor (tools/export_rigs.gd),
## and this node poses one Sprite2D per part from the per-frame tables, so the art can
## be any density. Characters without a rig.json fall back to baked frame sheets
## (sheet.json, tools/bake_characters.gd): layers stacked back to front, one row per
## variant. ECLIPSE's sheet is read through sheet() by the boss itself.
##
## The parts live in `_rig`, a CanvasGroup flipped for the facing and scaled to
## 1 / density: the figure is composed first, then tinted (hurt flash, charge glow)
## and faded (invulnerability blink) as one image, so joints never show double. Each
## part shows the shipped (squared) hero colours (Afterimage.part_material()).
##
## The near arm is swapped for the weapon arm at the frame's shoulder anchor and
## turned continuously about it:
##   IX     buster while shooting / charging (Ranger: the near arm and rifle as drawn,
##          torso upright, at the shoulder, as the frame sheets showed them)
##   SABLE  arm + saber while swinging, following the swing
##   ECHO   arm + pistol along the aim direction; crawler strip in mini form
## IX wears one armor variant at a time (the BODY slot's): atlas and tables swap
## together when part_armor changes.
##
## `player` can be the real player or a preview puppet with the same fields.

const ART := "res://art/characters/"
const SpriteFx = preload("res://scripts/fx/sprite_fx.gd")
const ArmorFx = preload("res://scripts/fx/armor_fx.gd")
const Afterimage = preload("res://scripts/fx/afterimage.gd")
const Autoloads = preload("res://scripts/core/autoloads.gd")
const PixelArt = preload("res://scripts/fx/pixel_art.gd")
const C_LV1 := Color("3de0ee")
const C_LV2 := Color("f0b84a")
const C_SABLE := Color("f08a3a")
const C_ECHO := Color("b78af3")
const ARM_SPRITES := ["buster", "saber", "pistol"]
## SaberAttack.Swing values.
const SW_NONE := 0
const SW_COMBO2 := 2
const SW_COMBO3 := 3
const SW_AIR := 4
const SW_DASH := 5
const SW_WALL := 6
const SW_COUNTER := 7
## SABLE slash crescents per swing: [radius, width, longest sweep (rad)].
## Scaled on the big X5/X6-era saber trails: outer radius at the tip of the long
## saber (about 0.9 of the swordsman's height), a band about 40% of the radius, and
## the trail keeps most of the sweep
## (over the head round to the ground in front); the air slash is a full spin.
const SLASH := {
	1: [45.0, 19.0, 2.6], 2: [44.0, 18.0, 2.4], 3: [49.0, 22.0, 3.2],
	4: [44.0, 18.0, 5.0], 6: [44.0, 18.0, 2.4], 7: [50.0, 23.0, 3.0],
}
## Per sword style multipliers [radius, width, sweep]: flash thin and long,
## crush thick and heavy, counter even.
const STYLE_SHAPE := [[1.0, 0.75, 1.25], [1.08, 1.35, 1.0], [1.0, 1.0, 1.1]]
## Seconds the counter flash and ECHO's transform burst last.
const COUNTER_FLASH := 0.14
const FORM_BURST := 0.3
## Transition clips and the base animations they lead into.
const CLIPS := {"run_start": ["run"], "dash_start": ["dash"], "dash_end": ["idle"], "land": ["idle"]}
## Seconds the warp beam falls before the sprite appears.
const BEAM_TIME := 0.3
## The figure is cut this far under the feet (world units), where the old frame cells
## ended: wing tips and coat tails must not show through the floor.
const CLIP_BELOW := 4.0
## Art at up to this many texels per world unit is pixel art (the 2x drawings): it is
## sampled nearest and kept on its texel grid like the old frame sheets (a part turned
## less than PIXEL_SNAP_ROT is drawn unturned, at a whole-texel offset), so outlines
## stay crisp instead of blurring at 1 texel per screen pixel. Denser art is filtered
## linearly and posed exactly.
const PIXEL_ART_DENSITY := 3.0
const PIXEL_SNAP_ROT := 0.035

static var _sheets := {}
static var _rigs := {}
static var _atlases := {}

var player
var character := "ix"
var part_armor := {"head": "neutral", "body": "neutral", "arm": "neutral", "leg": "neutral"}

var anim := ""
var frame := 0
var _anim_t := 0.0
## Frame-sheet fallback (characters without a rig.json).
var _sheet: Dictionary
var _layers := {}
var _arm: Sprite2D
## The picture: a CanvasGroup holding the part (or layer) sprites, flipped for the
## facing and scaled so its children sit in texels. Afterimages copy its children.
var _rig: CanvasGroup
## Part rig: the character's rig.json, the variant on screen and its rigs entry.
var _rigdata: Dictionary
var _variant := ""
var _cur: Dictionary
## One sprite per part of the variant, in rig.json order, and each part's pivot in
## its rect (texels).
var _parts: Array[Sprite2D] = []
var _pivots := PackedVector2Array()
## The variant is pixel art (see PIXEL_ART_DENSITY).
var _pixel := false
## Per part: only shown with the weapon arm / hidden while the weapon arm shows.
var _weapon_only := PackedByteArray()
var _arm_hide := PackedByteArray()
## Weapon arm at aim angle 0: [[part index, offset from the shoulder (world units),
## rotation], ...] in draw order, and the slot they take in the child order.
var _arm_parts := []
var _arm_slot := 0
## Whether the weapon arm is posed right now (child order follows it).
var _armed := false
var _anims: Dictionary
var _arm_name := ""
## Texels per world unit of the picture (the rig's density, or the sheet's "res").
var _texels := 1.0
## A 48-unit-tall body (the heroes) rather than a 32-unit one: effects scale with it.
var _tall := false
var _arm_angle := 0.0
var _mini: Sprite2D
var _mat: ShaderMaterial
var _front: Node2D
var _aura: Sprite2D
var _fx_clock := 0.0
var _prev_shoot := 0.0
var _prev_charge := 0
var _f := 1
var _was_floor := true
var _warp_t := 0.0
var _ghost_clock := 0.0
## Time in the current special phase ("<kind><phase>"), for wing / landing effects.
var _sp_key := ""
var _sp_t := 0.0
## ECHO copy form last frame, and time since it changed (transform burst).
var _echo_form := ""
var _form_t := 99.0
## Set from outside: "warp_in" when a stage starts, "victory" on mission complete.
var force_anim := "":
	set(value):
		force_anim = value
		_warp_t = 0.0


static func sheet(id: String) -> Dictionary:
	if _sheets.has(id):
		return _sheets[id]
	var dir := ART + id + "/"
	var meta = JSON.parse_string(FileAccess.get_file_as_string(dir + "sheet.json"))
	var data := {"meta": meta, "tex": {}, "extras": {}}
	for layer in meta.layers:
		data.tex[layer] = load(dir + layer + ".png")
	for name in meta.extras:
		data.extras[name] = load(dir + name + ".png")
	_sheets[id] = data
	return data


## Part rig of a character (art/characters/<id>/rig.json, see tools/export_rigs.gd),
## or {} when it has none and uses frame sheets (sheet()).
static func rig(id: String) -> Dictionary:
	if not _rigs.has(id):
		var data := {}
		var path := ART + id + "/rig.json"
		if FileAccess.file_exists(path):
			var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
			if typeof(parsed) == TYPE_DICTIONARY and int(parsed.get("format", 0)) == 1:
				data = parsed
		_rigs[id] = data
	return _rigs[id]


## Texture filter for character art at `density` texels per world unit: nearest for
## pixel art, linear for denser art (see PIXEL_ART_DENSITY).
static func texel_filter(density: float) -> CanvasItem.TextureFilter:
	if density <= PIXEL_ART_DENSITY:
		return CanvasItem.TEXTURE_FILTER_NEAREST
	return CanvasItem.TEXTURE_FILTER_LINEAR


## Variant of a rig an armor is drawn with: its own, else the closest older art
## (_sheet_row), else the first one.
static func rig_variant(rig_data: Dictionary, armor: String) -> String:
	var v := _sheet_row(armor, rig_data.variants)
	return v if rig_data.rigs.has(v) else String(rig_data.variants[0])


## Part atlas of a rig variant.
static func rig_atlas(id: String, variant: String) -> Texture2D:
	var key := id + "/" + variant
	if not _atlases.has(key):
		_atlases[key] = load(ART + id + "/" + String(rig(id).rigs[variant].atlas))
	return _atlases[key]


func _ready() -> void:
	_mat = ShaderMaterial.new()
	_mat.shader = Afterimage.group_shader()
	_rig = CanvasGroup.new()
	_rig.material = _mat
	# Poses are set per rendered frame: no blending between physics ticks.
	_rig.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(_rig)
	_rigdata = rig(character)
	if not _rigdata.is_empty():
		_ready_rig()
	else:
		_ready_sheet()
	_aura = Sprite2D.new()
	_aura.region_enabled = true
	_aura.position = _body_centre() + Vector2(0, -2)
	_aura.visible = false
	add_child(_aura)
	_front = Node2D.new()
	_front.draw.connect(_draw_front)
	add_child(_front)
	_play("idle")
	_apply()


## Part rig: the sprites are made per variant in _use_variant(); here only what all
## variants share.
func _ready_rig() -> void:
	_anims = _rigdata.anims
	_arm_name = _rigdata.get("weapon", "")
	_tall = true
	var extras: Dictionary = _rigdata.get("extras", {})
	if extras.has("mini"):
		# ECHO's crawler form: a small two-frame strip at its own density.
		var ex: Dictionary = extras.mini
		_mini = _sprite(load(ART + character + "/" + String(ex.file)), -Vector2(ex.origin[0], ex.origin[1]))
		_mini.texture_filter = texel_filter(float(ex.get("density", 2.0)))
		_mini.visible = false
	_use_variant(_wanted_variant())


## Frame sheets: one region sprite per layer, a weapon-arm sprite and the mini strip.
func _ready_sheet() -> void:
	_sheet = sheet(character)
	var meta: Dictionary = _sheet.meta
	_anims = meta.anims
	_texels = float(meta.get("res", 1))
	_rig.scale = Vector2(_f, 1.0) / _texels
	_tall = _texels > 1.0
	var origin := Vector2(meta.origin[0], meta.origin[1])
	for layer in meta.layers:
		_layers[layer] = _sprite(_sheet.tex[layer], -origin)
	for name in ARM_SPRITES:
		if meta.extras.has(name):
			_arm_name = name
			_arm = _sprite(_sheet.extras[name], Vector2.ZERO)
			_arm.visible = false
	if meta.extras.has("mini"):
		var ex: Dictionary = meta.extras.mini
		_mini = _sprite(_sheet.extras.mini, -Vector2(ex.origin[0], ex.origin[1]))
		_mini.visible = false


## A region sprite in the rig group (the group's material tints and fades them all).
## Each sprite shows the shipped hero colours (Afterimage.part_material()).
func _sprite(tex: Texture2D, offset: Vector2) -> Sprite2D:
	var s := Sprite2D.new()
	s.texture = tex
	s.centered = false
	s.offset = offset
	s.region_enabled = true
	s.material = Afterimage.part_material()
	_rig.add_child(s)
	return s


## Variant the rig should show: IX follows the armor worn (whole sets; the BODY slot
## decides), SABLE and ECHO have one.
func _wanted_variant() -> String:
	if character == "ix":
		return rig_variant(_rigdata, part_armor.get("body", "neutral"))
	return String(_rigdata.variants[0])


## Switches atlas, part list and tables to a variant of the rig. The sprites are a
## pool in rig.json order: variants differ in what they carry (cape, wings, shield,
## rifle, coat).
func _use_variant(v: String) -> void:
	_variant = v
	_cur = _rigdata.rigs[v]
	_texels = float(_cur.density)
	# The parts sit in texels of this variant's drawing: rescale the group with it.
	_rig.scale = Vector2(_f, 1.0) / _texels
	_pixel = _texels <= PIXEL_ART_DENSITY
	_rig.texture_filter = texel_filter(_texels)
	var tex := rig_atlas(character, v)
	var defs: Array = _cur.parts
	while _parts.size() < defs.size():
		_parts.append(_sprite(null, Vector2.ZERO))
	while _parts.size() > defs.size():
		var extra: Sprite2D = _parts.pop_back()
		extra.free()
	_pivots.resize(defs.size())
	var arm = _cur.arm
	var posed := {}
	var keep: Array = []
	if arm != null:
		for ap in arm.parts:
			posed[ap.name] = ap
		keep = arm.keep
	var index := {}
	_weapon_only.resize(defs.size())
	_arm_hide.resize(defs.size())
	_arm_slot = -1
	for i in defs.size():
		var d: Dictionary = defs[i]
		var s := _parts[i]
		s.texture = tex
		s.region_rect = Rect2(d.rect[0], d.rect[1], d.rect[2], d.rect[3])
		_pivots[i] = Vector2(d.pivot[0], d.pivot[1])
		s.offset = -_pivots[i]
		index[d.name] = i
		_weapon_only[i] = 1 if d.layer == "weapon" else 0
		# With the weapon arm out, the rest of the near arm goes unless it is kept (pads).
		_arm_hide[i] = 1 if (arm != null and d.layer == "near_arm" and not posed.has(d.name)
				and not keep.has(d.name)) else 0
		if posed.has(d.name) and _arm_slot < 0:
			_arm_slot = i
	_arm_parts = []
	if arm != null:
		for ap in arm.parts:
			if index.has(ap.name):
				_arm_parts.append([int(index[ap.name]), Vector2(ap.x, ap.y), float(ap.rot)])
	if _mini != null:
		var ex: Dictionary = _rigdata.extras.mini
		_mini.scale = Vector2.ONE * (_texels / float(ex.get("density", 2.0)))
	_mat.set_shader_parameter("clip_below", CLIP_BELOW * _texels)
	_armed = false
	_reorder()


## Child order of the part sprites: rig.json order, and while the weapon arm shows its
## parts in the arm's own order (blade under the arm, forearm over the upper arm) in
## the slot of the first of them. The mini strip stays last.
func _reorder() -> void:
	var order := []
	var in_arm := {}
	if _armed:
		for ap in _arm_parts:
			in_arm[ap[0]] = true
	for i in _parts.size():
		if _armed and i == _arm_slot:
			for ap in _arm_parts:
				order.append(ap[0])
		if not in_arm.has(i):
			order.append(i)
	for k in order.size():
		_rig.move_child(_parts[order[k]], k)


func _process(delta: float) -> void:
	var p = player
	# A benched party member's visual stays in the tree, hidden: it waits for its turn.
	if p == null or _field(p, "visual", self) != self:
		return
	_f = p.visual_facing()
	_rig.scale = Vector2(_f, 1.0) / _texels
	var prev := anim
	_pick(p, delta)
	_apply()
	_tint(p)
	_effects(p, delta, prev)
	queue_redraw()
	_front.queue_redraw()


func _pick(p, delta: float) -> void:
	var on_floor: bool = p.is_on_floor()
	var landed := on_floor and not _was_floor
	_was_floor = on_floor
	if force_anim != "":
		_pick_forced(p, delta, on_floor)
		return
	var base := "idle"
	var special: String = p.special_kind
	if p.is_hurt():
		# Light hit: "hurt". Heavy hit: "knockback" -> "down" -> "getup", or against a wall
		# "hurt" -> "down_wall" -> "getup" (player.gd hurt_anim()).
		base = "hurt"
		if p.has_method("hurt_anim") and _anims.has(p.hurt_anim()):
			base = p.hurt_anim()
	elif special in ["overdrive", "nova", "tag_strike"]:
		base = "rush"
	elif special == "skybreaker":
		base = "dive_rise" if p.special_phase == 0 else "dive"
	elif p.is_wall_sliding():
		base = "wall_slide"
	elif on_floor and (_field(p, "crouching", false) or (_mini == null and _field(p, "mini", false))) \
			and _anims.has("crouch"):
		# Crouching, or ducked in ECHO's small body (a partner that came in for ECHO
		# inside a crawl space; this character has no crawler sprite).
		base = "crouch"
		# Crouch slash (saber_attack.gd `low`): the kneeling thrust.
		var low_atk = _attack()
		if low_atk != null and low_atk.get("low") == true and _anims.has("crouch_slash"):
			base = "crouch_slash"
	elif p.air_dashing:
		base = "air_dash"
	elif p.is_dashing():
		base = "dash"
	elif p.flying or _field(p, "hovering", false):
		base = "fly"
	elif p.gliding:
		base = "glide"
	elif not on_floor:
		var vy: float = p.velocity.y
		if _field(p, "wall_lock_timer", 0.0) > 0.0 and vy < 0.0:
			base = "wall_kick"
		elif vy < -90.0:
			base = "jump"
		elif vy < 70.0:
			base = "apex"
		else:
			base = "fall"
	elif absf(p.velocity.x) > 1.0:
		base = "run"
	# 32-bit style transition clips: run / dash start, dash brake, landing.
	var next := base
	var anims: Dictionary = _anims
	if base == "dash" and not anim in ["dash", "dash_start"] and anims.has("dash_start"):
		next = "dash_start"
	elif base == "run" and anim in ["idle", "dash_end"] and anims.has("run_start"):
		next = "run_start"
	elif base == "idle" and anim in ["dash", "dash_start"] and on_floor and anims.has("dash_end"):
		next = "dash_end"
	elif base == "idle" and landed:
		next = "land"
	# Let a transition clip finish while what follows it is what we'd play anyway.
	if CLIPS.has(anim) and base in CLIPS[anim] and not _anim_done():
		next = anim
	if next != anim:
		var was := anim
		_play(next)
		if was == "crouch_slash" and next == "crouch":
			# Already down: straight to the held crouch, not standing up into it again.
			_anim_t = 99.0
		elif was == "down_wall" and next == "getup":
			# Slumped sitting (wall or edge behind): no room for the sit-up frame.
			_anim_t = 1.0 / float(anims.getup.fps)
	else:
		_anim_t += delta
	# The flinch plays once: the recoil frame, then the recovery frame held (the shared
	# animation table loops "hurt" for the hidden boss).
	if anim == "hurt":
		_anim_t = minf(_anim_t, 1.5 / float(anims.hurt.fps))


## Stage start (beam in, then "warp_in") and mission complete ("victory").
func _pick_forced(p, delta: float, on_floor: bool) -> void:
	if force_anim == "warp_in":
		_warp_t += delta
		_rig.visible = _warp_t >= BEAM_TIME
		if _warp_t >= BEAM_TIME and (absf(p.velocity.x) > 1.0 or not on_floor or p.is_hurt()):
			force_anim = ""
			_rig.visible = true
			return
		if _warp_t < BEAM_TIME:
			return
	if anim != force_anim:
		_play(force_anim)
	else:
		_anim_t += delta
	if force_anim == "warp_in" and _anim_done():
		force_anim = ""


func _anim_done() -> bool:
	var a: Dictionary = _anims.get(anim, {})
	if a.is_empty() or a.loop:
		return false
	return _anim_t * float(a.fps) >= a.frames.size()


func _play(name: String) -> void:
	anim = name
	_anim_t = 0.0


func _apply() -> void:
	var a: Dictionary = _anims[anim]
	var frames: Array = a.frames
	var i := int(_anim_t * float(a.fps))
	i = i % frames.size() if a.loop else mini(i, frames.size() - 1)
	frame = int(frames[i])
	var is_mini: bool = _mini != null and player != null and _field(player, "mini", false)
	var armed := _arm_shown()
	if _rigdata.is_empty():
		_apply_sheet(is_mini, armed)
	else:
		_apply_rig(is_mini, armed)
	if _mini != null:
		_mini.visible = is_mini
		if is_mini:
			var ex: Dictionary = _sheet.meta.extras.mini if _rigdata.is_empty() else _rigdata.extras.mini
			var step := int(_field(player, "anim_time", 0.0) * 10.0) % 2 if absf(player.velocity.x) > 1.0 else 0
			_mini.region_rect = Rect2(step * ex.cell[0], 0, ex.cell[0], ex.cell[1])


## Part rig: every part takes its transform from the frame's row; the weapon arm's
## parts are turned about the frame's near shoulder instead.
func _apply_rig(is_mini: bool, armed: bool) -> void:
	var v := _wanted_variant()
	if v != _variant:
		_use_variant(v)
	armed = armed and not _arm_parts.is_empty()
	if armed != _armed:
		_armed = armed
		_reorder()
	var row: Array = _cur.frames[frame]
	var k := _texels
	for i in _parts.size():
		var s := _parts[i]
		s.visible = not is_mini and (armed or _weapon_only[i] == 0) and not (armed and _arm_hide[i] == 1)
		if not s.visible:
			continue
		var e: Array = row[i]
		_place_part(i, Vector2(e[0], e[1]) * k, e[2], e[3])
	if armed and not is_mini:
		var sh: Array = _cur.shoulder[frame]
		var base := Vector2(sh[0], sh[1])
		for ap in _arm_parts:
			_place_part(ap[0], (base + (ap[1] as Vector2).rotated(_arm_angle)) * k, float(ap[2]) + _arm_angle, 1.0)


## Puts part `i` with its pivot on `at` (texels of the rig group), turned by `rot` and
## scaled by `sc`. Pixel art keeps the texel grid of the old frame sheets: an almost
## unturned part is drawn unturned with its rect on whole texels.
func _place_part(i: int, at: Vector2, rot: float, sc: float) -> void:
	var s := _parts[i]
	if _pixel and absf(rot) < PIXEL_SNAP_ROT and is_equal_approx(sc, 1.0):
		rot = 0.0
		at = (at - _pivots[i]).round() + _pivots[i]
	s.position = at
	s.rotation = rot
	s.scale = Vector2(sc, sc)


## Look-dev and tests: poses frame `f` of the variant worn right now, with the weapon
## arm out at `angle` if `armed`, and returns how many part sprites show (0 without a
## rig). The next _process puts the animation back.
func pose_frame(f: int, armed := false, angle := 0.0) -> int:
	if _rigdata.is_empty():
		return 0
	frame = clampi(f, 0, int(_rigdata.frame_count) - 1)
	_arm_angle = angle
	_apply_rig(false, armed)
	var shown := 0
	for s in _parts:
		if s.visible:
			shown += 1
	return shown


## Frame sheets: every layer shows the frame's cell of its variant row; the weapon
## arm is one sprite with a column per angle.
func _apply_sheet(is_mini: bool, armed: bool) -> void:
	var meta: Dictionary = _sheet.meta
	var cw: int = meta.cell[0]
	var ch: int = meta.cell[1]
	var variants: Array = meta.variants
	var arm_index := -1
	if armed:
		var n: int = meta.extras[_arm_name].angles.size()
		arm_index = posmod(int(round(_arm_angle / (TAU / n))), n)
	for layer in meta.layers:
		var s: Sprite2D = _layers[layer]
		var row := 0
		if character == "ix":
			row = maxi(variants.find(_sheet_row(part_armor.get(meta.layer_slot[layer], "neutral"), variants)), 0)
		s.region_rect = Rect2(frame * cw, row * ch, cw, ch)
		s.visible = not is_mini and not (arm_index >= 0 and layer == "near_arm")
	if _arm != null:
		_arm.visible = arm_index >= 0 and not is_mini
		if _arm.visible:
			var ex: Dictionary = meta.extras[_arm_name]
			var row := 0
			if character == "ix":
				row = maxi(variants.find(part_armor.get("arm", "neutral")), 0)
			_arm.region_rect = Rect2(arm_index * ex.cell[0], row * ex.cell[1], ex.cell[0], ex.cell[1])
			var sh: Array = _shoulder_table()[frame]
			_arm.position = Vector2(sh[0], sh[1]) - Vector2(ex.origin[0], ex.origin[1])


## Animations that show the animated near arm only (no weapon arm): rushes, dives and
## every hit reaction.
const NO_WEAPON_ARM := ["rush", "dive_rise", "dive", "hurt", "knockback", "down", "down_wall", "getup"]


## True while the weapon arm replaces the animated near arm. Also keeps _arm_angle up
## to date: the saber's swing angle or the pistol's aim, continuous, in the
## facing-right frame (0 = forward, + = downwards); the buster points forward.
func _arm_shown() -> bool:
	var p = player
	if p == null or _arm_name == "" or anim in NO_WEAPON_ARM:
		return false
	match _arm_name:
		"buster":
			_arm_angle = 0.0
			return p.shoot_pose_timer > 0.0 or p.charge_level() > 0
		"saber":
			var atk = _attack()
			if atk == null or atk.swing == SW_NONE:
				return false
			_arm_angle = _swing_angle(atk)
		"pistol":
			var atk = _attack()
			var aim: Vector2 = atk.aim() if atk != null else Vector2(_f, 0)
			_arm_angle = Vector2(aim.x * _f, aim.y).angle()
	return true


## The player's attack module if it is this character's, else null. A party keeps one
## visual per character: a benched member's visual stays in the tree, and a new one is
## made (and posed once) while the attack module is still the leaving character's, so
## neither may read a module of another kind (SABLE's saber vs. ECHO's pistols).
func _attack():
	var p = player
	if p == null or _field(p, "character", character) != character:
		return null
	var atk = _field(p, "attack", null)
	if atk == null:
		return null
	match character:
		"sable":
			return atk if atk.get("swing") != null and atk.get("ix_mode") != true else null
		"echo":
			return atk if atk.has_method("aim") else null
		"ix":
			return atk if atk.get("ix_mode") == true else null
	return atk


## Blade angle in the facing-right frame (0 = forward, + = downwards).
func _swing_angle(atk) -> float:
	var k: float = clampf(atk.swing_t / maxf(atk.swing_len, 0.001), 0.0, 1.0)
	return _swing_angle_at(int(atk.swing), k)


static func _swing_angle_at(swing: int, k: float) -> float:
	match swing:
		SW_AIR:
			return -PI * 0.5 + k * TAU * 1.25
		SW_DASH:
			return 0.05
		SW_COMBO2:
			return lerpf(1.2, -1.9, k)
		SW_COMBO3:
			return lerpf(-2.6, 1.5, k)
	return lerpf(-2.1, 1.25, k)


## Sprite effects (art/fx): dash smoke, landing dust, wall sparks, muzzle flash,
## charge aura.
func _effects(p, delta: float, prev_anim: String) -> void:
	_fx_clock += delta
	var on_floor: bool = p.is_on_floor()
	if anim in ["dash", "dash_start"] and on_floor and _fx_clock >= 0.07:
		_fx_clock = 0.0
		_spawn("dash_smoke", Vector2(-9.0 * _f, -6.0), true)
	elif p.is_wall_sliding() and _fx_clock >= 0.1:
		_fx_clock = 0.0
		_spawn("wall_spark", Vector2(-8.0 * _f, -10.0), true)
	if anim == "land" and prev_anim != "land":
		_spawn("land_dust", Vector2(0, -5.0), true)
	if _arm_name == "buster":
		var st: float = p.shoot_pose_timer
		if st > _prev_shoot + 0.01:
			_spawn(ArmorFx.muzzle_strip(_family("arm"), _prev_charge), muzzle(), false, 24.0)
		_prev_shoot = st
	elif _arm_name == "pistol":
		var st: float = p.shoot_pose_timer
		var atk = _attack()
		if st > _prev_shoot + 0.01 and atk != null and not _field(p, "mini", false):
			var aim: Vector2 = atk.aim()
			_spawn("muzzle_echo", atk.muzzle(aim), false, 26.0)
		_prev_shoot = st
		var form: String = atk.form if atk != null else ""
		if form != _echo_form:
			_echo_form = form
			_form_t = 0.0
		else:
			_form_t += delta
	var charge: int = p.charge_level()
	_prev_charge = charge
	_aura.visible = charge > 0
	if charge > 0:
		_aura.texture = SpriteFx.strip(ArmorFx.charge_strip(_family("arm"), charge))
		var cw := _aura.texture.get_width() / 4
		_aura.region_rect = Rect2((int(p.anim_time * 14.0) % 4) * cw, 0, cw, _aura.texture.get_height())
	_afterimages(p, delta)


## Sheet row for an armor: its own row once its art is baked, otherwise the closest
## older armor art (Brave / Defense -> crimson brawler, Boost / Ranger -> white knight).
const ROW_FALLBACK := {"brave": "vanguard", "defense": "vanguard", "boost": "aero", "ranger": "aero"}


static func _sheet_row(armor: String, variants: Array) -> String:
	return armor if variants.has(armor) else ROW_FALLBACK.get(armor, "neutral")


## Armor family worn in `slot` (IX only; SABLE / ECHO count as neutral).
func _family(slot: String) -> String:
	return part_armor.get(slot, "neutral") if character == "ix" else "neutral"


## Colour of SABLE / ECHO / IX for moves that are not armor-specific.
func _char_color() -> Color:
	return C_SABLE if character == "sable" else (C_ECHO if character == "echo" else C_LV1)


## Afterimages: rushes and dives always; dashes when the LEG armor gives them weight
## (Vanguard ground dash attack, Aero / Ultimate air dash).
func _afterimages(p, delta: float) -> void:
	var key: String = String(p.special_kind) + str(p.special_phase)
	if key != _sp_key:
		_sp_key = key
		_sp_t = 0.0
	else:
		_sp_t += delta
	_ghost_clock += delta
	if not (p is Node2D) or not visible:
		return
	var every := 0.0
	var color := Color.WHITE
	var alpha := 0.45
	var life := 0.18
	var special: String = p.special_kind
	if special in ["overdrive", "drive", "nova"]:
		every = 0.05
		color = ArmorFx.ghost(ArmorFx.SPECIAL_FAMILY[special])
	elif special in ["skybreaker", "dive"] and p.special_phase == 1:
		every = 0.03
		color = ArmorFx.ghost(ArmorFx.SPECIAL_FAMILY[special])
	elif special == "tag_strike":
		every = 0.05
		color = _char_color()
	elif character == "ix" and p.air_dashing and _family("leg") in ["aero", "ultimate", "brave", "boost"]:
		every = 0.05
		color = ArmorFx.ghost(_family("leg"))
	elif character == "ix" and p.is_dashing() and not p.air_dashing and _family("leg") in ["vanguard", "boost", "defense"]:
		every = 0.06
		color = ArmorFx.ghost(_family("leg"))
		alpha = 0.4
		life = 0.16
	if every <= 0.0:
		_ghost_clock = 0.0
		return
	if _ghost_clock >= every:
		_ghost_clock = 0.0
		Afterimage.capture(_rig, p, color, alpha, life)


func _spawn(name: String, offset: Vector2, world: bool, speed := 18.0) -> void:
	var fx := SpriteFx.new()
	fx.setup(name, speed)
	fx.scale.x = _f
	if world:
		fx.top_level = true
		add_child(fx)
		fx.global_position = global_position + offset
	else:
		fx.position = offset
		add_child(fx)


func _tint(p) -> void:
	var frame_n := Engine.get_physics_frames()
	# Invincibility. After a hit (player.gd hit_blink) the body flickers on and off, 3
	# frames each, once control is back and the white hit flash is over, so the hit
	# reaction itself stays readable. The short windows after a tag, a parry or a special
	# only shimmer translucent. "Reduce flashes": a steady dim for both.
	# Only the body fades, as one composed image (the group shader's `fade`): slash
	# trails, auras and the other effects this node draws stay solid, and the node's own
	# modulate is left to the caller (the gallery darkens it into a silhouette).
	var fade := 1.0
	if p.invuln_timer > 0.0 and not p.is_hurt() and _field(p, "hit_flash", 0.0) <= 0.0:
		if _field(p, "hit_blink", false):
			fade = 0.5 if not Autoloads.flashes() else (0.0 if frame_n % 6 >= 3 else 1.0)
		else:
			fade = 0.6 if not Autoloads.flashes() else (0.35 if frame_n % 4 < 2 else 1.0)
	var amount := 0.0
	var tint := Color.WHITE
	if _field(p, "hit_flash", 0.0) > 0.0:
		# The moment a hit lands: a white strobe ("reduce flashes": a steady light tint).
		if not Autoloads.flashes():
			amount = 0.3
		elif frame_n % 4 < 2:
			amount = 0.85
	elif p.charge_level() == 2 or p.special_kind != "":
		var fam := _family("arm")
		if ArmorFx.SPECIAL_FAMILY.has(p.special_kind):
			fam = ArmorFx.SPECIAL_FAMILY[p.special_kind]
		# Armored IX glows in its energy's mid tone (a light tint would bleach white armor).
		tint = ArmorFx.energy(fam)[1] if character == "ix" and fam != "neutral" else C_LV2
		# "Reduce flashes": a steady glow instead of the strobe.
		if not Autoloads.flashes():
			amount = 0.18
		elif frame_n % 6 < 3:
			amount = 0.4
	_mat.set_shader_parameter("tint", tint)
	_mat.set_shader_parameter("amount", amount)
	_mat.set_shader_parameter("fade", fade)


## Opacity the body picture is drawn with right now (the invincibility blink; 1 when
## solid). The effects round it are not faded.
func body_alpha() -> float:
	return float(_mat.get_shader_parameter("fade"))


## Rig entry of the armor worn right now. Read at call time, not from the sprites:
## a shot can ask for its muzzle before the next rendered frame.
func _anchor_rig() -> Dictionary:
	return _rigdata.rigs[_wanted_variant()]


## Frame sheets: near-shoulder positions per frame in texels (IX: of the armor worn
## on the arm, since every armor drawing has its own build).
func _shoulder_table() -> Array:
	var meta: Dictionary = _sheet.meta
	if character == "ix" and meta.has("shoulders"):
		var v := _sheet_row(part_armor.get("arm", "neutral"), meta.variants)
		if meta.shoulders.has(v):
			return meta.shoulders[v]
	return meta.shoulder


func _shoulder() -> Vector2:
	var sh := shoulder_right()
	return Vector2(sh.x * _f, sh.y)


## Effect scale: the heroes stand about 1.5x taller than the 32-unit characters.
func _fx_k() -> float:
	return 1.5 if _tall else 1.0


## A four-point glint (light catching an edge) centred on `p` (local).
func _glint(ci: CanvasItem, p: Vector2, r: float, col: Color) -> void:
	var c := p.round()
	var rr := maxf(roundf(r), 1.0)
	ci.draw_line(c - Vector2(rr, 0), c + Vector2(rr, 0), col, 1.0)
	ci.draw_line(c - Vector2(0, rr), c + Vector2(0, rr), col, 1.0)


## Middle of the drawn body (local): effects centred on the character use it. The
## heroes stand about 48 units tall, the other characters about 32.
func _body_centre() -> Vector2:
	return Vector2(0, -24) if _tall else Vector2(0, -14)


## Near shoulder of the frame on screen, facing right (local to the player, world units).
func shoulder_right() -> Vector2:
	if not _rigdata.is_empty():
		var at: Array = _anchor_rig().shoulder[frame]
		return Vector2(at[0], at[1])
	var sh: Array = _shoulder_table()[frame]
	return Vector2(sh[0], sh[1]) / _texels


## Muzzle of IX's buster for the frame on screen, facing right (local to the player):
## the fist, or Ranger's rifle muzzle. Shots leave from here (player.gd shot_origin()).
func muzzle_right() -> Vector2:
	if not _rigdata.is_empty():
		if _arm_name != "buster":
			return Vector2(13, -15)
		var at: Array = _anchor_rig().muzzle[frame]
		return Vector2(at[0], at[1])
	var meta: Dictionary = _sheet.meta
	if not meta.extras.has("buster"):
		return Vector2(13, -15)
	var ex: Dictionary = meta.extras.buster
	var tip: Array = ex.tip
	var tips: Dictionary = ex.get("tips", {})
	var v := _sheet_row(part_armor.get("arm", "neutral"), meta.variants)
	if character == "ix" and tips.has(v):
		tip = tips[v]
	return shoulder_right() + Vector2(tip[0], tip[1]) / _texels


## ECHO's pistol barrel end for an aim (facing-right space), local to the player: the
## near shoulder plus the pistol arm's tip turned to the aim's angle.
func pistol_tip(aim_right: Vector2) -> Vector2:
	if not _rigdata.is_empty():
		var arm = _anchor_rig().arm
		if _arm_name != "pistol" or arm == null:
			return shoulder_right() + aim_right.normalized() * 12.0
		return shoulder_right() + Vector2(arm.tip[0], arm.tip[1]).rotated(aim_right.angle())
	var ex: Dictionary = _sheet.meta.extras.get("pistol", {})
	var tip: Array = ex.get("tip", [])
	if tip.size() < 2:
		return shoulder_right() + aim_right.normalized() * 12.0
	return shoulder_right() + Vector2(tip[0], tip[1]).rotated(aim_right.angle()) / _texels


## The same muzzle with the facing applied.
func muzzle() -> Vector2:
	var m := muzzle_right()
	return Vector2(m.x * _f, m.y)


static func _field(p, key: String, fallback):
	var v = p.get(key)
	return fallback if v == null else v


# --- effects (drawn unflipped, x mirrored by hand) ---------------------------------------

func _v(x: float, y: float) -> Vector2:
	return Vector2(x * _f, y)


## Behind the sprites: speed streaks, armor special auras and wings, thrusters, warp beam.
func _draw() -> void:
	var p = player
	if p == null:
		return
	var t: float = p.anim_time
	var special: String = p.special_kind
	var strobe := Autoloads.flashes()
	if p.air_dashing or special in ["overdrive", "drive", "nova", "tag_strike"]:
		var c := _char_color()
		if ArmorFx.SPECIAL_FAMILY.has(special):
			c = ArmorFx.energy(ArmorFx.SPECIAL_FAMILY[special])[1]
		elif character == "ix" and p.air_dashing and _family("leg") != "neutral":
			c = ArmorFx.energy(_family("leg"))[1]
		var fk := _fx_k()
		for i in 5:
			var y := (-26.0 + i * 5.5) * fk
			var x0 := -_f * (8.0 + (i % 2) * 4.0) * fk
			draw_line(Vector2(x0, y), Vector2(x0 - _f * (14.0 + i * 3.0) * fk, y), Color(c, 0.6 - i * 0.1), 1.0)
	if force_anim == "warp_in" and _warp_t < BEAM_TIME + 0.12:
		var c := _char_color()
		var k := clampf(_warp_t / BEAM_TIME, 0.0, 1.0)
		# From above the top of the visible area, whatever its height.
		var view_top := to_local(get_canvas_transform().affine_inverse() * Vector2.ZERO).y
		var top := minf(-320.0, view_top - 8.0)
		var bottom := lerpf(top, -2.0, k)
		draw_rect(Rect2(-3, top, 6, bottom - top), Color(c, 0.85))
		draw_rect(Rect2(-1, top, 2, bottom - top), Color(1, 1, 1, 0.9))
		if k >= 1.0:
			draw_rect(Rect2(-8, -3, 16, 3), Color(c, 0.7))
	match special:
		"overdrive", "drive":
			_draw_rush_sparks(t, ArmorFx.SPECIAL_FAMILY[special])
		"nova":
			_draw_nova_aura(t, strobe)
		"skybreaker", "dive":
			_draw_sky_breaker(int(p.special_phase), special == "dive")
	if _field(p, "barrier_timer", 0.0) > 0.0:
		_draw_barrier(t, float(p.barrier_timer))
	if p.flying or _field(p, "hovering", false):
		_draw_thrusters(t)
	elif character == "ix" and _field(p, "gliding", false):
		_draw_glide_wisps(t)


## Defense armor HEX BARRIER: a hexagon-meshed dome round IX that flickers out at
## the end.
func _draw_barrier(t: float, left: float) -> void:
	var c: Array = ArmorFx.energy("defense")
	var fade := clampf(left / 0.5, 0.0, 1.0)
	if left < 0.5 and Autoloads.flashes() and int(t * 20.0) % 2 == 0:
		fade *= 0.4
	# The dome encloses the drawn body (the heroes stand taller).
	var tall := _tall
	var centre := _body_centre()
	var r := 27.0 if tall else 20.0
	var rows := 5 if tall else 3
	var cols := 7 if tall else 5
	draw_circle(centre, r, Color(c[1], 0.12 * fade))
	PixelArt.ring(self, centre, r - 1.0, r, Color(c[2], 0.75 * fade))
	# A ripple running outwards and glints circling the dome.
	var ripple := fmod(t * 1.5, 1.0)
	PixelArt.ring(self, centre, r + ripple * 7.0, r + ripple * 7.0 + 1.0, Color(c[2], 0.5 * (1.0 - ripple) * fade))
	for i in 4:
		var a := t * 1.2 + i * TAU / 4.0
		_glint(self, centre + Vector2(cos(a), sin(a)) * (r - 1.0), 2.0, Color(c[3], 0.9 * fade))
	# Hex mesh: offset rows of small hexagons inside the dome.
	for row in rows:
		for col in cols:
			var hc := centre + Vector2(-(cols - 1) * 3.0 + col * 6.0 + (row % 2) * 3.0, -(rows - 1) * 3.0 - 2.0 + row * 6.0)
			if hc.distance_to(centre) > r - 4.0:
				continue
			var pts := PackedVector2Array()
			for k in 7:
				pts.append(hc + Vector2.from_angle(k * TAU / 6.0 + t * 0.6) * 3.0)
			draw_polyline(pts, Color(c[2], 0.35 * fade), 1.0)


## Pixel at facing-space (x, y): mirrored by hand like _v, so a 1px cell stays a cell.
func _dot(ci: CanvasItem, x: float, y: float, size: Vector2, col: Color) -> void:
	var px := x if _f > 0 else -x - size.x
	ci.draw_rect(Rect2(Vector2(px, y).round(), size), col)


func _ellipse_pts(c: Vector2, rx: float, ry: float, n := 20) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in n:
		var a := i * TAU / n
		pts.append(c + Vector2(cos(a) * rx, sin(a) * ry))
	return pts


func _ellipse_ring(ci: CanvasItem, c: Vector2, rx: float, ry: float, col: Color) -> void:
	var pts := _ellipse_pts(c, rx, ry)
	pts.append(pts[0])
	ci.draw_polyline(pts, col, 1.0)


## Energy blade (Sky Breaker wing): narrow root, widest just past the middle, sharp tip.
func _blade(root: Vector2, dir: Vector2, length: float, width: float, ramp: Array, alpha := 0.85) -> void:
	var n := Vector2(-dir.y, dir.x)
	var tip := root + dir * length
	var mid := root + dir * length * 0.55
	draw_colored_polygon(PackedVector2Array([root, mid + n * width, tip, mid - n * width * 0.45]),
			Color(ramp[1], alpha))
	draw_line(root.round(), tip.round(), Color(ramp[2], alpha), 1.0)
	draw_rect(Rect2(tip.round() - Vector2(1, 1), Vector2(2, 2)), Color(ramp[3], alpha))


## Boost Drive / Overdrive Rush: a wind cone thrown ahead, long speed streaks, sparks
## scraping off the boots and glints peeling off behind, in the special's colours.
func _draw_rush_sparks(t: float, fam: String) -> void:
	var e: Array = ArmorFx.energy(fam)
	var k := _fx_k()
	var cy := _body_centre().y
	var flick := Autoloads.flashes() and int(t * 30.0) % 2 == 0
	draw_colored_polygon(PackedVector2Array([_v(4 * k, cy - 20 * k), _v(28 * k, cy), _v(4 * k, cy + 20 * k),
			_v(13 * k, cy)]), Color(e[1], 0.22 if flick else 0.34))
	draw_polyline(PackedVector2Array([_v(7 * k, cy - 15 * k), _v(28 * k, cy), _v(7 * k, cy + 15 * k)]),
			Color(e[3] if flick else e[2], 0.9), 1.0)
	draw_polyline(PackedVector2Array([_v(12 * k, cy - 8 * k), _v(22 * k, cy), _v(12 * k, cy + 8 * k)]),
			Color(e[2], 0.7), 1.0)
	for i in 6:
		var y := cy + (-15.0 + i * 6.0) * k
		var length := (18.0 + fmod(t * 90.0 + i * 7.0, 14.0)) * k
		draw_line(_v(-6 * k, y), _v(-6 * k - length, y), Color(e[1], 0.45), 1.0)
		draw_line(_v(-6 * k, y), _v(-6 * k - length * 0.45, y), Color(e[2], 0.75), 1.0)
	for i in 10:
		var q := fmod(t * 4.0 + i * 0.1, 1.0)
		var col: Color = e[3] if q < 0.25 else (e[2] if q < 0.6 else e[0])
		_dot(self, -4.0 - q * 34.0 * k, -1.0 - sin(q * PI) * (3.0 + (i % 3) * 3.0) * k,
				Vector2(2, 1) if q < 0.4 else Vector2.ONE, col)
	for i in 3:
		var q := fmod(t * 2.2 + i / 3.0, 1.0)
		_glint(self, _v(-10.0 * k - q * 26.0 * k, cy + (i - 1) * 10.0 * k), 3.0 * (1.0 - q) + 1.0,
				Color(e[3], 1.0 - q))


## Nova Strike: a gold energy shell in violet and gold rings, rotating rays, a long
## comet tail and glints streaming off behind.
func _draw_nova_aura(t: float, strobe: bool) -> void:
	var gold: Array = ArmorFx.energy("ultimate")
	var violet: Array = ArmorFx.accent("ultimate")
	var k := _fx_k()
	var c := _body_centre()
	var pulse := 1.0 + (0.08 * sin(t * 40.0) if strobe else 0.0)
	var rx := 15.0 * k * pulse
	var ry := 21.0 * k * pulse
	# Light fills (bright tones at low alpha brighten the scene instead of greying it).
	draw_colored_polygon(_ellipse_pts(c, rx + 5.0, ry + 5.0, 28), Color(gold[2], 0.1))
	draw_colored_polygon(_ellipse_pts(c, rx, ry, 28), Color(gold[3], 0.16))
	draw_colored_polygon(_ellipse_pts(c, rx * 0.55, ry * 0.55, 20), Color(violet[3], 0.18))
	_ellipse_ring(self, c, rx - 3.0, ry - 3.0, Color(violet[3], 0.65))
	_ellipse_ring(self, c, rx, ry, Color(gold[2], 0.95))
	_ellipse_ring(self, c, rx + 5.0, ry + 5.0, Color(gold[1], 0.45))
	for i in 8:
		var a := t * 3.0 + i * TAU / 8.0
		var d := Vector2(cos(a), sin(a) * ry / rx)
		draw_line(c + d * rx * 0.9, c + d * (rx + (7.0 if i % 2 == 0 else 3.5) * k), Color(gold[3], 0.85), 1.0)
	for i in 5:
		var y := c.y + (-12.0 + i * 6.0) * k
		var pts := PackedVector2Array()
		for q in 9:
			pts.append(_v(-rx * 0.6 - q * 5.0 * k, y + (i - 2) * q * 0.8))
		draw_polyline(pts, Color(gold[1] if i % 2 == 0 else violet[2], 0.85 - absf(i - 2) * 0.2), 1.0)
	for i in 4:
		var q := fmod(t * 2.0 + i * 0.25, 1.0)
		_glint(self, _v(-rx - q * 30.0 * k, c.y + (i - 1.5) * 9.0 * k), 3.0 * (1.0 - q) + 0.5, Color(gold[3], 1.0 - q))


## Brave Dive / Sky Breaker: a raised blade of light (Brave) or wings of light (Aero)
## on the rise, a wide column of light riding the dive, and rings, pillars of light and
## grit spreading from the landing.
func _draw_sky_breaker(phase: int, brave := false) -> void:
	var blue: Array = ArmorFx.energy("brave" if brave else "aero")
	var k := _fx_k()
	var cy := _body_centre().y
	match phase:
		0:
			var q := clampf(_sp_t / 0.2, 0.0, 1.0)
			var ease := 1.0 - (1.0 - q) * (1.0 - q)
			var grow := 0.4 + 0.6 * ease
			if brave:
				var root := _v(5.0 * k, cy - 2.0 * k)
				var d := Vector2(0.15 * _f, -1).normalized()
				_blade(root, d, 52.0 * k * grow, 10.0 * k, blue, 0.28)
				_blade(root, d, 46.0 * k * grow, 4.6 * k, blue)
				_blade(root, d, 36.0 * k * grow, 2.0 * k, blue, 1.0)
				_glint(self, root + d * 46.0 * k * grow, 4.0 + 2.0 * sin(_sp_t * 40.0), blue[3])
				for i in 8:
					var a := _sp_t * 6.0 + i * TAU / 8.0
					var p := root + d * 26.0 * k * ease + Vector2(cos(a) * 13.0 * k, sin(a) * 6.0 * k)
					draw_rect(Rect2(p.round(), Vector2.ONE), Color(blue[2] if i % 2 == 0 else blue[3], 0.95))
				return
			var root := cy - 4.0 * k
			for i in 2:
				var a := 0.2 + i * 0.4
				var d := Vector2(sin(a * ease) * _f, -cos(a * ease))
				_blade(_v(2 * k, root), d, (14.0 + i * 4.0) * k * grow, 2.6 * k, blue, 0.45)
			for i in 3:
				var a := (0.45 + i * 0.45) * ease
				var d := Vector2(-sin(a) * _f, -cos(a))
				_blade(_v(-4 * k, root), d, (24.0 + i * 5.0) * k * grow, 7.0 * k, blue, 0.28)
				_blade(_v(-4 * k, root), d, (21.0 + i * 4.0) * k * grow, (4.4 - i * 0.7) * k, blue)
		1:
			var w := 12.0 * k
			var top := -84.0 * k
			draw_rect(Rect2(-w, top, w * 2.0, cy - top), Color(blue[0], 0.22))
			draw_rect(Rect2(-w * 0.55, top + 4, w * 1.1, cy - top - 4), Color(blue[1], 0.38))
			draw_rect(Rect2(-w * 0.25, top + 8, w * 0.5, cy - top - 8), Color(blue[2], 0.62))
			draw_rect(Rect2(-1, top + 12, 2, cy - top - 12), Color(blue[3], 0.95))
			draw_colored_polygon(PackedVector2Array([Vector2(-w, -6), Vector2(w, -6), Vector2(0, 10.0 * k)]),
					Color(blue[2], 0.55))
			draw_colored_polygon(PackedVector2Array([Vector2(-w * 0.45, -6), Vector2(w * 0.45, -6), Vector2(0, 6.0 * k)]),
					Color(blue[3], 0.85))
			for i in 8:
				var q := fmod(_sp_t * 6.0 + i * 0.125, 1.0)
				var x := (-w - 3.0 if i % 2 == 0 else w + 2.0) + float(i % 3 - 1) * 2.0
				draw_rect(Rect2(x, cy - q * 70.0 * k, 1, 8), Color(blue[2], 1.0 - q))
		_:
			var q := clampf(_sp_t / 0.2, 0.0, 1.0)
			var fade := 1.0 - q
			var rx := (8.0 + q * 40.0) * k
			var ry := (2.0 + q * 5.0) * k
			draw_colored_polygon(_ellipse_pts(Vector2(0, -1), rx, ry, 24), Color(blue[1], 0.25 * fade))
			_ellipse_ring(self, Vector2(0, -1), rx * 1.25, ry * 1.25, Color(blue[0], 0.6 * fade))
			_ellipse_ring(self, Vector2(0, -1), rx, ry, Color(blue[2], fade))
			_ellipse_ring(self, Vector2(0, -1), rx * 0.62, ry * 0.6, Color(blue[3], 0.9 * fade))
			for i in 6:
				var x := cos(i * TAU / 6.0 + 0.3) * rx * 0.9
				var h := (12.0 + (i % 3) * 7.0) * k * fade
				draw_rect(Rect2(x - 0.5, -1.0 - h, 1, h), Color(blue[2], 0.85 * fade))
			for i in 8:
				var p := Vector2((i - 3.5) * 5.0 * k * q, -2.0 - sin(q * PI) * (8.0 + (i % 3) * 4.0) * k)
				draw_rect(Rect2(p.round(), Vector2.ONE), Color(blue[3] if i % 2 == 0 else blue[1], fade))


## Flight / hover jets from the boots in the LEG armor's energy colour (ECHO violet),
## plus drifting motes off Aero / Ultimate wings.
func _draw_thrusters(t: float) -> void:
	var ramp: Array
	if character == "echo":
		ramp = [C_ECHO.darkened(0.4), C_ECHO, C_ECHO.lightened(0.5), Color.WHITE]
	else:
		ramp = ArmorFx.energy(_family("leg"))
	for x in [-1.0, 3.0]:
		var flame := 5.0 + fmod(t * 50.0 + x, 3.0)
		draw_colored_polygon(PackedVector2Array([_v(x - 2, 0), _v(x + 2, 0), _v(x, flame)]), Color(ramp[1], 0.85))
		draw_colored_polygon(PackedVector2Array([_v(x - 1, 0), _v(x + 1, 0), _v(x, flame * 0.6)]), ramp[2])
		_dot(self, x - 0.5, 0.0, Vector2.ONE, ramp[3])
	if character == "ix" and _family("leg") in ["aero", "ultimate"]:
		for i in 3:
			var k := fmod(t * 2.5 + i / 3.0, 1.0)
			_dot(self, -7.0 - k * 12.0, -24.0 + i * 3.0 + k * 4.0, Vector2.ONE, Color(ramp[2], 1.0 - k))


## Aero BODY glide: wind wisps peeling off the back.
func _draw_glide_wisps(t: float) -> void:
	var ramp: Array = ArmorFx.energy(_family("body"))
	for i in 3:
		var k := fmod(t * 3.0 + i / 3.0, 1.0)
		_dot(self, -6.0 - k * 14.0, -22.0 + i * 3.0 + k * 2.0, Vector2(2, 1), Color(ramp[2], (1.0 - k) * 0.8))


## In front of the sprites: charge aura, saber trails, parry, ECHO form marks.
func _draw_front() -> void:
	var p = player
	if p == null:
		return
	var t: float = p.anim_time
	var frame_n := Engine.get_physics_frames()
	var atk = _attack()
	if character in ["sable", "ix"] and atk != null:
		if atk.swing != SW_NONE:
			_saber_trail(atk)
			if int(atk.swing) == SW_COUNTER and atk.swing_t < COUNTER_FLASH:
				_counter_flash(atk)
		if atk.parry_t > 0.0:
			_parry_guard(atk, t)
	if character == "echo" and atk != null:
		var mini: bool = _field(p, "mini", false)
		if not mini and atk.form == "turret":
			_turret_reticle(t)
		elif not mini and atk.copy != "":
			_copy_icon(t)
		if _form_t < FORM_BURST:
			_form_burst(Vector2(0, -6) if mini else _body_centre())
	match p.special_kind:
		"overdrive":
			_draw_claw_ram(t)
		"nova":
			_draw_nova_core(t)
	var charge: int = p.charge_level()
	if charge <= 0:
		return
	var cc := ArmorFx.charge_color(_family("arm"), charge)
	_front.draw_circle(muzzle(), 1.5 + (frame_n % 3) * 0.5, cc)


## Overdrive Rush: a magenta energy wedge thrown ahead of the claw, with talon streaks.
func _draw_claw_ram(t: float) -> void:
	var red: Array = ArmorFx.energy("vanguard")
	var k := _fx_k()
	var flick := Autoloads.flashes() and int(t * 30.0) % 2 == 0
	var top := _v(13 * k, -31 * k)
	var tip := _v(26 * k, -16 * k)
	var bot := _v(13 * k, -1 * k)
	_front.draw_colored_polygon(PackedVector2Array([top, tip, bot, _v(17 * k, -16 * k)]),
			Color(red[1], 0.35 if flick else 0.5))
	_front.draw_colored_polygon(PackedVector2Array([_v(15 * k, -25 * k), _v(23 * k, -16 * k), _v(15 * k, -7 * k), _v(18 * k, -16 * k)]),
			Color(red[2], 0.55))
	_front.draw_polyline(PackedVector2Array([top, tip, bot]), red[3] if flick else red[2], 1.0)
	for i in 3:
		var y := (-22.0 + i * 6.0) * k
		_front.draw_line(_v(8 * k, y), _v((20.0 - absf(i - 1) * 3.0) * k, y + (i - 1) * 1.5), Color(red[2], 0.9), 1.0)


## Nova Strike: a gold eight-point star at the chest.
func _draw_nova_core(t: float) -> void:
	var gold: Array = ArmorFx.energy("ultimate")
	var k := _fx_k()
	var c := (_body_centre() + _v(9.0 * k, 4.0)).round()
	var r := 7.0 * k + (fmod(t * 20.0, 3.0) if Autoloads.flashes() else 0.0)
	_front.draw_circle(c, 3.0 * k, Color(gold[1], 0.5))
	for d in [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
		_front.draw_line(c, c + d * r, gold[2], 1.0)
	for d in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
		_front.draw_line(c, c + d * r * 0.45, gold[3], 1.0)
	_front.draw_rect(Rect2(c - Vector2(1, 1), Vector2(3, 3)), gold[3])


## SABLE's slash: a crescent in the sword style's colours swept behind the blade
## (dark wide band, mid band, bright rim, white leading edge along the blade).
## The leading edge follows the blade, which turns continuously.
func _saber_trail(atk) -> void:
	var c := _shoulder()
	var style := clampi(int(atk.style), 0, 2)
	var ramp: Array = ArmorFx.saber(style)
	var swing := int(atk.swing)
	var k: float = clampf(atk.swing_t / maxf(atk.swing_len, 0.001), 0.0, 1.0)
	var fade := 1.0 - smoothstep(0.7, 1.0, k)
	if swing == SW_DASH:
		_dash_thrust(c, ramp, k, fade)
		return
	var arc := slash_arc(swing, style, _arm_angle)
	if arc.is_empty():
		return
	var a0: float = arc[0]
	var a1: float = arc[1]
	var radius: float = arc[2]
	var width: float = arc[3]
	var sweep := a1 - a0
	# A solid band (outer glow, dark body, bright core) with a white-hot outer rim
	# along most of the sweep, like the big X5/X6-era trails.
	_crescent(c, a0, a1, radius + 4.0, width + 8.0, Color(ramp[1], 0.16 * fade))
	_crescent(c, a0, a1, radius, width, Color(ramp[0], 0.6 * fade))
	_crescent(c, a0 + sweep * 0.12, a1, radius - 1.0, width * 0.75, Color(ramp[1], 0.85 * fade))
	_crescent(c, a0 + sweep * 0.3, a1, radius - 1.0, width * 0.4, Color(ramp[2], 0.9 * fade))
	_crescent(c, a0 + sweep * 0.2, a1, radius, 3.0, Color(ramp[3], 0.95 * fade))
	var d1 := Vector2(cos(a1) * _f, sin(a1))
	_front.draw_line((c + d1 * (radius - width)).round(), (c + d1 * radius).round(), Color(ramp[3], fade), 1.0)
	var tip := c + d1 * radius
	# Sparkles riding the arc.
	for i in 5:
		var q := fmod(k * 2.0 + i * 0.2, 1.0)
		var a := lerpf(a0 + sweep * 0.3, a1, q)
		var sp := c + Vector2(cos(a) * _f, sin(a)) * (radius - width * 0.35)
		_glint(_front, sp, 1.0 + q * 1.5, Color(ramp[3], fade * q))
	if style == 1:
		# Crush: embers thrown off the blade tip, falling.
		for i in 4:
			var q := fmod(k * 2.0 + i * 0.25, 1.0)
			var ang := a1 + (i - 1.5) * 0.5
			var pos := tip + Vector2(cos(ang) * _f, sin(ang)) * q * 9.0 + Vector2(0, q * q * 6.0)
			_front.draw_rect(Rect2(pos.round(), Vector2.ONE), Color(ramp[2] if q < 0.5 else ramp[0], fade))
	elif style == 0 and Autoloads.flashes() and int(k * 12.0) % 2 == 0:
		# Flash: a glint on the blade tip.
		var g0 := tip.round()
		_front.draw_line(g0 - Vector2(2, 0), g0 + Vector2(2, 0), ramp[3], 1.0)
		_front.draw_line(g0 - Vector2(0, 2), g0 + Vector2(0, 2), ramp[3], 1.0)


## [a0, a1, radius, width] of a slash crescent for the current blade angle, or []
## while the sweep is still too short (under 0.75 rad). a1 is the blade's own angle.
static func slash_arc(swing: int, style: int, blade_angle: float) -> Array:
	var g: Array = SLASH.get(swing, SLASH[1])
	var m: Array = STYLE_SHAPE[clampi(style, 0, 2)]
	var a1 := blade_angle
	var dir := -1.0 if swing == SW_COMBO2 else 1.0
	var sweep := minf(g[2] * m[2], absf(a1 - _swing_angle_at(swing, 0.0)))
	# A crescent shorter than ~45 degrees reads as a flag on the blade: wait for the sweep.
	if sweep < 0.75:
		return []
	return [a1 - dir * sweep, a1, g[0] * m[0], g[1] * m[1]]


## Tapered band from angle a0 (thin tail) to a1 (full width at the blade), as a
## polygon around centre c, mirrored for facing f.
static func crescent_points(c: Vector2, a0: float, a1: float, r: float, w: float, f: int) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var inner := PackedVector2Array()
	var n := maxi(10, int(ceil(absf(a1 - a0) / 0.2)))
	for i in n + 1:
		var t := float(i) / n
		var a := lerpf(a0, a1, t)
		var d := Vector2(cos(a) * f, sin(a))
		pts.append(c + d * r)
		inner.append(c + d * (r - maxf(w * (0.2 + 0.8 * t), 0.8)))
	inner.reverse()
	pts.append_array(inner)
	return pts


func _crescent(c: Vector2, a0: float, a1: float, r: float, w: float, col: Color) -> void:
	_front.draw_colored_polygon(crescent_points(c, a0, a1, r, w, _f), col)


## Dash slash: a lunging thrust of light ahead of the blade, with speed streaks.
func _dash_thrust(c: Vector2, ramp: Array, k: float, fade: float) -> void:
	var reach := 26.0 + 24.0 * minf(k * 3.0, 1.0)
	var base := c + _v(6, 0)
	var tip := c + _v(6.0 + reach, 0)
	_front.draw_colored_polygon(PackedVector2Array([base + Vector2(0, -8), tip + _v(4, 0), base + Vector2(0, 8)]),
			Color(ramp[1], 0.2 * fade))
	_front.draw_colored_polygon(PackedVector2Array([base + Vector2(0, -4.5), tip, base + Vector2(0, 4.5)]),
			Color(ramp[1], 0.6 * fade))
	_front.draw_colored_polygon(PackedVector2Array([base + Vector2(0, -2), tip, base + Vector2(0, 2)]),
			Color(ramp[2], 0.9 * fade))
	_front.draw_line(base.round(), tip.round(), Color(ramp[3], fade), 1.0)
	_glint(_front, tip, 3.0, Color(ramp[3], fade))
	for i in 4:
		var y := -9.0 + i * 6.0
		_front.draw_line(c + _v(-4.0 - i * 3.0, y), c + _v(-22.0 - i * 5.0, y), Color(ramp[1], 0.5 * fade), 1.0)


## Parry window: a guard arc in the style colour with a glint running along it.
func _parry_guard(atk, t: float) -> void:
	var ramp: Array = ArmorFx.saber(int(atk.style))
	var mid := 0.0 if _f > 0 else PI
	var c := _v(10, -16)
	_front.draw_arc(c, 12.0, mid - 1.2, mid + 1.2, 12, Color(ramp[1], 0.85), 2.0)
	_front.draw_arc(c, 10.0, mid - 0.9, mid + 0.9, 10, Color(ramp[2], 0.6), 1.0)
	var g := c + Vector2.from_angle(mid + sin(t * 18.0) * 1.1) * 12.0
	_front.draw_rect(Rect2(g.round() - Vector2(1, 1), Vector2(2, 2)), ramp[3])


## Successful parry: a star burst and a ring where the blow was caught.
func _counter_flash(atk) -> void:
	var k: float = atk.swing_t / COUNTER_FLASH
	var bright := Autoloads.flashes()
	var c := _v(12, -16).round()
	var r := 4.0 + k * 10.0
	var core: Color = Color.WHITE if bright else ArmorFx.GOLD[2]
	var a := (1.0 - k) * (1.0 if bright else 0.6)
	for i in 8:
		var d := Vector2.from_angle(i * PI / 4.0)
		var length := r if i % 2 == 0 else r * 0.55
		_front.draw_line(c, c + d * length, Color(core if i % 2 == 0 else ArmorFx.GOLD[1], a), 1.0)
	_front.draw_arc(c, 6.0 + k * 14.0, 0.0, TAU, 16, Color(ArmorFx.saber(int(atk.style))[2], a), 1.0)


## ECHO turret form: four target brackets turning around the pistol.
func _turret_reticle(t: float) -> void:
	var c := _shoulder()
	var rr := 12.0 * _fx_k()
	for i in 4:
		var ang := t * 1.5 + i * PI * 0.5
		var p0 := c + Vector2.from_angle(ang) * rr
		_front.draw_line(p0, p0 + Vector2.from_angle(ang + PI * 0.5) * 3.0, ArmorFx.ECHO_VIOLET[1], 1.0)
		_front.draw_line(p0, p0 - Vector2.from_angle(ang) * 3.0, ArmorFx.ECHO_VIOLET[1], 1.0)
	_front.draw_rect(Rect2(c.round() - Vector2(1, 1), Vector2(2, 2)), ArmorFx.ECHO_GREEN[2])


## ECHO holding copy data: a small violet data diamond bobbing over the head.
func _copy_icon(t: float) -> void:
	var c := (_v(-6, -34 * _fx_k()) + Vector2(0, roundf(sin(t * 4.0)))).round()
	_front.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -3), c + Vector2(2, 0), c + Vector2(0, 3),
			c + Vector2(-2, 0)]), ArmorFx.ECHO_VIOLET[1])
	_front.draw_rect(Rect2(c, Vector2.ONE), ArmorFx.ECHO_VIOLET[3])


## ECHO transform (copy form on / off): an expanding data diamond and flying bits.
func _form_burst(c: Vector2) -> void:
	var k := _form_t / FORM_BURST
	var r := 4.0 + k * 18.0
	var a := 1.0 - k
	var ring := PackedVector2Array([c + Vector2(0, -r), c + Vector2(r, 0), c + Vector2(0, r), c + Vector2(-r, 0),
			c + Vector2(0, -r)])
	_front.draw_polyline(ring, Color(ArmorFx.ECHO_VIOLET[2], a), 1.0)
	for i in 8:
		var d := Vector2.from_angle(i * PI / 4.0 + 0.4)
		var col: Color = ArmorFx.ECHO_GREEN[2] if i % 2 == 0 else ArmorFx.ECHO_VIOLET[1]
		_front.draw_rect(Rect2((c + d * r * 0.8).round(), Vector2.ONE), Color(col, a))
