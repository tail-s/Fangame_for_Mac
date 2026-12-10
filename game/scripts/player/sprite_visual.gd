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
##          torso upright, at the shoulder, as the frame sheets showed them); the Brave
##          blade follows its swing like SABLE's, with a beam drawn from the fist
##   SABLE  arm + saber while swinging, following the swing
##   ECHO   arm + pistol along the aim direction; crawler strip in mini form
## IX wears one armor variant at a time (the BODY slot's): atlas and tables swap
## together when part_armor changes.
##
## Attacks move the whole body (phase 17):
##   Shooting (buster, pistols): while shoot_pose_timer runs or a charge is held, the
##   animation becomes its "<base>_shoot" stance (same frames and clock: legs from the
##   base, the upper body leaning into the shot, head level). On top, at run time: the
##   far arm (rig "far_arm") grips the weapon (IX: the buster's wrist / Ranger's rifle;
##   ECHO aiming diagonally: under the near pistol), slid along it where a stance or a
##   kick puts the grip out of reach (_far_target), or, for ECHO aiming level, holds its
##   own pistol out, firing every other shot; every shot kicks the upper body and the
##   firing arm back on its own frame (more for charged shots), a held charge trembles.
##   ECHO aiming straight up raises the pistol beside the head (ARM_RAISED: the forearm
##   moved back over the ear, the face moved clear in front of it) with the far forearm
##   across under the chin bracing the raised arm; diagonally up the arm goes behind the
##   head. The stance shows for this character's own shots: a visual that comes in on a
##   tag while the partner's shot timer still runs (or a charge is held) does not take it.
##   Slashes (SABLE, Brave IX): "slash1/2/3", "slash_air", "slash_dash", "slash_wall"
##   and "crouch_slash" play by swing progress (PROGRESS_ANIMS) while the body can play
##   them (_slash_fits: the spin in the air, the ground cuts on the floor, the wall cut
##   on the wall; otherwise the body does what it is doing and the arm follows the
##   blade); the blade angle eases through anticipation, strike and follow-through
##   (_swing_angle_at); the crouch slash turns the sword arm round flat along the floor
##   (a horizontal sweep seen from the side, _sweep_angle_at) in front of the body, its
##   trail skimming on along the floor as far as the cut reaches. After a
##   slash, from one chained combo cut into the next and out of a shooting stance, the
##   body recovers: every joint eases from where it was drawn into the pose that follows,
##   parts staying on their parents, and the feet step there one after the other, lifted
##   (_recover(), _snapshot(), _blend_parts(), RECOVER). Shots and hits cut straight in; a
##   ground slash cuts in above the hips while the feet step into its footing. A special
##   started mid-swing (Brave Dive) has the body: the paused cut is not drawn.
##   Shot anchors (shoulder_right / muzzle_right / pistol_tip) come from the tables of
##   the frame shown (ECHO's raised pistol from raise_of()); the kick, tremor, head aim
##   and recovery are drawn only.
##
## `player` can be the real player or a preview puppet with the same fields.

const ART := "res://art/characters/"
const SpriteFx = preload("res://scripts/fx/sprite_fx.gd")
const HdFx = preload("res://scripts/fx/hd_fx.gd")
const HdDraw = preload("res://scripts/hd/hd_draw.gd")
const HdStyle = preload("res://scripts/hd/hd_style.gd")
const SaberAttack = preload("res://scripts/player/saber_attack.gd")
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
const SW_COMBO1 := 1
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

# --- attack motions (phase 17) ---
## Suffix of the shooting stances (tools/sprites/anims.gd SHOOT_BASES).
const SHOOT := "_shoot"
## Slash animation per swing, played by swing progress (the parry counter is the big
## third cut). The crouch slash ("low" swing) is "crouch_slash".
const PROGRESS_ANIMS := {SW_COMBO1: "slash1", SW_COMBO2: "slash2", SW_COMBO3: "slash3", SW_AIR: "slash_air",
		SW_DASH: "slash_dash", SW_WALL: "slash_wall", SW_COUNTER: "slash3"}
## Bones whose parts stay put when the upper body kicks (the legs).
const LEG_BONES := ["n_thigh", "n_boot", "f_thigh", "f_boot"]
## Recoil per shot level (0 plain, 1 mid charge, 2 full charge): seconds, upper-body
## turn back about the pelvis (rad), upper-body shift back (units), muzzle kick up
## (rad), firing arm pulled back along itself (units).
const KICK := [[0.08, 0.06, 0.5, 0.13, 0.8], [0.12, 0.1, 0.9, 0.24, 1.3], [0.2, 0.16, 1.8, 0.38, 2.2]]
## The kick is KICK_START of the way out on the frame the shot leaves, full KICK_RISE
## later, then eases back over the rest of its time.
const KICK_START := 0.7
const KICK_RISE := 1.0 / 60.0
## Tremor of a held charge (units, mid / full charge).
const TREMOR := [0.0, 0.1, 0.2]
## ECHO's head follows the aim this much (rad per rad), within these limits.
const HEAD_AIM := 0.5
const HEAD_AIM_UP := -0.5
const HEAD_AIM_DOWN := 0.3
## ECHO's pistol arm aimed diagonally up (steeper than this) is drawn behind the head,
## so the raised arm never covers the face; its hand comes out past the cheek.
const ARM_BEHIND_HEAD := -0.6
## Aimed straight up (steeper than ARM_RAISED) the arm is raised in front, beside the
## head (over the ear and the hair at the back of it), so the hand and the pistol show
## and the far hand can brace the arm: the forearm's line is moved RAISE_BACK units back
## from where the frame it is built on (the stance's base) puts it, the elbow staying on
## the upper arm (_raise()); the head looks up HEAD_RAISED and moves forward, at most
## HEAD_RAISED_MAX, until its neck is HEAD_CLEAR in front of that line, so the arm
## passes behind the face. The shot leaves the raised pistol (pistol_tip()), within 2
## units of the old line.
const ARM_RAISED := -1.2
const RAISE_BACK := -1.6
const HEAD_RAISED := -0.12
const HEAD_CLEAR := 5.3
const HEAD_RAISED_MAX := 1.6
## ECHO aiming straight up: the far hand braces the raised arm from the front, this far
## up the upper arm (0 shoulder .. 1 elbow) and this far out from it (units).
const BRACE_UP := [0.85, 1.6]
## ECHO aiming diagonally down (between LEVEL_AIM and BRACE_DOWN_MAX, rad): the far hand
## braces the near forearm from above, this far along it (0 elbow .. 1 under the pistol's
## grip) and this far out from its line (units).
const BRACE_DOWN := [0.8, 1.6]
const BRACE_DOWN_MAX := 1.2
## The far hand slides along the weapon from its grip when a stance or a kick puts the
## grip out of reach (_far_target()): out towards the muzzle at most this far (units).
const GRIP_SLIDE := 3.5
## ECHO's far arm holds its own pistol out (and fires every other shot) while the aim
## is within this of level; otherwise its hand grips under the near pistol. Its barrel
## ends FAR_LEAD (units) past the near pistol's along the aim, where its shots leave
## (echo_attack.gd SPAWN_SLACK).
const LEVEL_AIM := 0.2
const FAR_LEAD := 1.0
## Crouch slash, the blade swept round flat along the floor: a horizontal turn seen from
## the side (0 = straight ahead), the side nearer the viewer dipping SWEEP_DEPTH of the
## reach on screen, the plane tilted SWEEP_TILT forward-down so the blade ends low along
## the floor ahead. The wind-up turns the blade from drawn back behind the body
## (SWEEP_BACK) round to beside it (SWEEP_FROM, its tip in front of the body) by the time
## the hitbox goes live (SWEEP_LIVE of the swing, saber_attack.gd); the strike sweeps it
## round the front to straight ahead by SWEEP_DONE, inside the hit window. Its trail
## stays in front of the body and its leading edge skims on along the floor (from
## SKIM[0] to SKIM[1] of the swing) to the hitbox's front edge.
const SWEEP_BACK := 0.62 * PI
const SWEEP_FROM := 0.45 * PI
const SWEEP_LIVE := 0.2
const SWEEP_DONE := 0.55
const SWEEP_DEPTH := 0.24
const SWEEP_TILT := 0.3
const SKIM := [0.3, 0.5]
## Dash slash: the sword arm drawn back, then thrust out (units along the blade).
const THRUST_BACK := -2.5
const THRUST_OUT := 2.5
## Brave IX's beam blade: length past the fist (units) and widths of its glow and core.
const BEAM_LEN := 31.0
const BEAM_W := [3.2, 1.6, 0.7]
## Recovery after a slash (seconds per slash animation): the body eases from its last
## slash pose into what follows (idle, the held crouch, a run, the dash brake...), the
## combo finisher longest. A combo cut chained into the next eases into it in
## CHAIN_BLEND. Hit poses and forced animations cut straight in.
const RECOVER := {"slash1": 0.15, "slash2": 0.15, "slash3": 0.24, "slash_air": 0.12, "slash_dash": 0.18,
		"slash_wall": 0.12, "crouch_slash": 0.15}
const CHAIN_BLEND := 0.06
## Out of a shooting stance the weapon comes down and the body straightens in this
## long (seconds); into one it cuts at once (the shot is instant).
const STANCE_BLEND := 0.1
## A recovery whose start differs from its target by more than this torso turn (rad: the
## air spin landing upside down) cuts instead: parts eased one by one would fold.
const RECOVER_MAX_TURN := 1.2
## Into a ground slash the upper body cuts in at once (the strike starts there), the
## feet step into the slash's footing over this long (seconds).
const SLASH_STEP_IN := 0.1
## A recovery eases joints, not loose parts: every part turns from its old angle to its
## new one and sits where its parent (PARENT_BONE; accessories on their bone, weapon
## parts on the forearm) now carries it, so elbows, knees and the neck stay closed. The
## legs step: each ankle travels from where it stood to where it goes (two-bone IK from
## the hip, the knee bending as in the new pose), the foot that travels further first
## (STEP_FIRST / STEP_SECOND: spans of the recovery), lifted STEP_LIFT of each unit it
## travels past STEP_MIN (at most STEP_LIFT_MAX) when on the floor, so feet never slide
## through each other.
const PARENT_BONE := {"head": "torso", "n_upper": "torso", "f_upper": "torso", "n_fore": "n_upper",
		"f_fore": "f_upper", "n_thigh": "torso", "f_thigh": "torso", "n_boot": "n_thigh", "f_boot": "f_thigh"}
const STEP_FIRST := [0.0, 0.55]
const STEP_SECOND := [0.45, 1.0]
const STEP_MIN := 1.0
const STEP_LIFT := 0.4
const STEP_LIFT_MAX := 1.8
const STEP_STRAIGHT := 0.6
const STEP_FLIP := 0.35
## What a recovery eases (_blend_parts()): everything, only the legs (stepping into a
## slash), or all but the legs (out of a shooting stance: the legs are the base's).
enum Blend { ALL, LEGS, UPPER }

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
var _hd_aura: Node2D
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
## Attack motions (see the header): swing progress driving a slash animation (< 0:
## none), the crouch slash's sweep angle (< 0: none), the dash thrust reach.
var _progress := -1.0
var _sweep := -1.0
var _reach := 0.0
## Per part: kicked with the upper body / turned with the head.
var _upper := PackedByteArray()
var _with_head := PackedByteArray()
var _head_part := -1
## Far arm posed at run time: [[part index, joint ("shoulder" / "elbow"), rest]].
var _far_parts := []
## Weapon arm drawn behind the head (ECHO aiming steeply up); far arm drawn in front
## of the torso (its hand gripping the weapon across the chest).
var _arm_behind := false
var _far_front := false
var _torso_part := -1
## Weapon arm anchors at aim 0 from the shoulder (world units): the fist (blade root /
## charge light) and the tip; and where the arm on screen puts them and the end of
## Brave's beam (facing right, local), for the effects drawn over it.
var _fist_at := Vector2.ZERO
var _tip_at := Vector2.ZERO
var _drawn := {"shoulder": Vector2.ZERO, "fist": Vector2.ZERO, "tip": Vector2.ZERO, "beam": Vector2.ZERO}
## Recoil: time since the last shot, its level and which hand fired (1 = ECHO's far
## pistol); the shoot timer seen last frame.
var _kick_t := 99.0
var _kick_level := 0
var _kick_hand := 0
var _kick_prev := 0.0
## The visual was benched (another party member's) last frame; it has been the active
## one at least once.
var _benched := false
var _seen := false
## The shoot timer running when this visual came in on a tag is the partner's: no
## stance for it until this character fires (or it runs out). _inherit_st: its value
## last frame.
var _inherited := false
var _inherit_st := 0.0
## Recovery (see the header): each part's transform as drawn when it began (texels of
## the rig group; _snap_on: the part showed), time into it, its length (0: none) and
## what it eases.
var _snap_xf: Array[Transform2D] = []
var _snap_pos := PackedVector2Array()
var _snap_rot := PackedFloat32Array()
var _snap_scale := PackedVector2Array()
var _snap_skew := PackedFloat32Array()
var _snap_on := PackedByteArray()
var _blend_t := 0.0
var _blend_len := 0.0
var _blend_kind := Blend.ALL
## How far the recovery is this frame (1 = the new pose as it is).
var _blend_w := 1.0
## Per part: the part carrying it (-1: none), its far joint from the pivot (texels,
## unturned; _has_tip 0: the rig has none), the parts parents first, and the legs as
## [thigh, boot] pairs.
var _parent := PackedInt32Array()
var _tips := PackedVector2Array()
var _has_tip := PackedByteArray()
var _blend_order := PackedInt32Array()
var _legs := []
## Weapon arm: the part index of its forearm (the raised arm's elbow, -1: none) and
## ECHO's raise this frame (_raise(): [elbow shift, upper-arm turn] in the arm's frame).
var _arm_fore := -1
var _raised := false
var _raise_shift := Vector2.ZERO
var _raise_turn := 0.0
## Where the far hand holds on this frame (world units; INF: ECHO's own far pistol out),
## how far it slid to stay in reach and the side its elbow bends to (_far_target()).
var _far_grip := Vector2(INF, INF)
var _far_slide := 0.0
var _far_bend := 1.0
## Stance frame -> the frame it is built on, per character (pistol_tip()).
static var _base_frames := {}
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
	# Solid and untinted until the first _tint() (body_alpha() can be asked at once).
	_mat.set_shader_parameter("tint", Color.WHITE)
	_mat.set_shader_parameter("amount", 0.0)
	_mat.set_shader_parameter("fade", 1.0)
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
	# HD aura (scripts/fx/hd_fx.gd) for the strips it paints; the 1x sprite otherwise.
	_hd_aura = HdFx.new()
	_hd_aura.position = _aura.position
	_hd_aura.visible = false
	add_child(_hd_aura)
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
	_upper.resize(defs.size())
	_with_head.resize(defs.size())
	_head_part = -1
	_torso_part = -1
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
		# Older rigs carry no "attach": the layer tells legs from the rest.
		var bone: String = String(d.get("attach", d.name))
		_upper[i] = 0 if (bone in LEG_BONES or d.layer in ["near_leg", "far_leg"]) else 1
		_with_head[i] = 1 if bone == "head" else 0
		if d.name == "head":
			_head_part = i
		elif d.name == "torso":
			_torso_part = i
		# With the weapon arm out, the rest of the near arm goes unless it is kept (pads).
		_arm_hide[i] = 1 if (arm != null and d.layer == "near_arm" and not posed.has(d.name)
				and not keep.has(d.name)) else 0
		if posed.has(d.name) and _arm_slot < 0:
			_arm_slot = i
	_link_parts(defs, index)
	_arm_parts = []
	_arm_fore = -1
	if arm != null:
		_tip_at = Vector2(arm.tip[0], arm.tip[1])
		_fist_at = _tip_at
		for ap in arm.parts:
			if index.has(ap.name):
				_arm_parts.append([int(index[ap.name]), Vector2(ap.x, ap.y), float(ap.rot)])
				if ap.name == "n_fore":
					_arm_fore = int(index[ap.name])
			if ap.name in ["blade", "light"]:
				_fist_at = Vector2(ap.x, ap.y)
	_far_parts = []
	var far = _cur.get("far_arm")
	if far != null and _cur.has("far_shoulder"):
		for fp in far.parts:
			if index.has(fp.name):
				_far_parts.append([int(index[fp.name]), String(fp.joint), float(fp.rest)])
	if _mini != null:
		var ex: Dictionary = _rigdata.extras.mini
		_mini.scale = Vector2.ONE * (_texels / float(ex.get("density", 2.0)))
	_mat.set_shader_parameter("clip_below", CLIP_BELOW * _texels)
	_armed = false
	_blend_len = 0.0
	_reorder()


## Who carries whom (PARENT_BONE; an accessory its bone, a weapon part the forearm),
## the limbs' far joints, the order a recovery eases them in (parents first) and the
## legs. `index`: part name -> index.
func _link_parts(defs: Array, index: Dictionary) -> void:
	var n := defs.size()
	_parent.resize(n)
	_tips.resize(n)
	_has_tip.resize(n)
	for i in n:
		var d: Dictionary = defs[i]
		var bone: String = String(d.get("attach", d.name))
		var up := ""
		if bone == "weapon":
			up = "n_fore"
		elif bone != String(d.name):
			up = bone
		else:
			up = PARENT_BONE.get(String(d.name), "")
		_parent[i] = int(index.get(up, -1))
		_has_tip[i] = 1 if d.has("tip") else 0
		_tips[i] = Vector2(d.tip[0], d.tip[1]) - _pivots[i] if d.has("tip") else Vector2.ZERO
	var depth := {}
	for i in n:
		var k := 0
		var at := _parent[i]
		while at >= 0 and k < n:
			k += 1
			at = _parent[at]
		depth[i] = k
	var order := range(n)
	order.sort_custom(func(a: int, b: int) -> bool: return depth[a] < depth[b] or (depth[a] == depth[b] and a < b))
	_blend_order = PackedInt32Array(order)
	_legs = []
	for side in ["n", "f"]:
		if index.has(side + "_thigh") and index.has(side + "_boot"):
			_legs.append([int(index[side + "_thigh"]), int(index[side + "_boot"])])


## Child order of the part sprites: rig.json order, and while the weapon arm shows its
## parts in the arm's own order (blade under the arm, forearm over the upper arm) in
## the slot of the first of them, or just under the head while _arm_behind. The mini
## strip stays last.
func _reorder() -> void:
	var order := []
	var in_arm := {}
	if _armed:
		for ap in _arm_parts:
			in_arm[ap[0]] = true
	var front := _far_front and _torso_part >= 0
	if front:
		for fp in _far_parts:
			in_arm[fp[0]] = true
	var slot := _head_part if _arm_behind and _head_part >= 0 else _arm_slot
	# Bracing ECHO's raised arm, the far forearm crosses under the chin, over the head.
	var far_slot := _head_part if _raised and _head_part >= 0 else _torso_part
	for i in _parts.size():
		if _armed and i == slot:
			for ap in _arm_parts:
				order.append(ap[0])
		if not in_arm.has(i):
			order.append(i)
		if front and i == far_slot:
			# The far arm in its own order (forearm under the upper arm), over the chest.
			for fp in _far_parts:
				order.append(fp[0])
	for k in order.size():
		_rig.move_child(_parts[order[k]], k)


func _process(delta: float) -> void:
	var p = player
	if p == null:
		return
	# A benched party member's visual stays in the tree, hidden: it waits for its turn.
	if _field(p, "visual", self) != self:
		_benched = true
		return
	if _benched:
		_benched = false
		_resync(p)
	elif not _seen:
		# First frame on screen. A party's other member is made on its first tag, and the
		# shot timer it finds may be the partner's (a party player has a `visual`).
		_sync_shots(p, p.get("visual") != null)
	_seen = true
	_watch_inherited(p)
	_f = p.visual_facing()
	_rig.scale = Vector2(_f, 1.0) / _texels
	var prev := anim
	_pick(p, delta)
	_blend_t += delta
	_motion(p, delta)
	_apply()
	_tint(p)
	_effects(p, delta, prev)
	queue_redraw()
	_front.queue_redraw()


## A benched visual tagged back in: what it saw before the bench is stale (in the air,
## mid-warp, an old shot timer), so it takes the player's state as it is now instead of
## replaying a landing, the warp beam or a muzzle flash nobody fired.
func _resync(p) -> void:
	_was_floor = p.is_on_floor()
	_sync_shots(p, true)
	if force_anim == "warp_in":
		force_anim = ""
	_rig.visible = true
	# No animation to carry on from: _pick() starts straight on what the player is doing
	# (no run start, dash brake or landing clip, no shooting stance left over).
	anim = ""
	_anim_t = 0.0
	_blend_len = 0.0


## Takes the player's shot bookkeeping as it is now, so nothing fired before this frame
## kicks or flashes. `tagged`: a running shot timer is the partner's (_inherited).
func _sync_shots(p, tagged: bool) -> void:
	var st := float(_field(p, "shoot_pose_timer", 0.0))
	_prev_shoot = st
	_kick_prev = st
	_kick_t = 99.0
	_prev_charge = p.charge_level()
	_inherited = tagged and st > 0.0
	_inherit_st = st


## A partner's shot timer stops counting as soon as this character fires (the timer
## jumps up) or it runs out.
func _watch_inherited(p) -> void:
	if not _inherited:
		return
	var st := float(_field(p, "shoot_pose_timer", 0.0))
	if st <= 0.0 or st > _inherit_st + 0.01:
		_inherited = false
	_inherit_st = st


## The animation a shooting stance is built on ("run_shoot" -> "run").
static func _base_name(a: String) -> String:
	return a.trim_suffix(SHOOT)


func _pick(p, delta: float) -> void:
	var on_floor: bool = p.is_on_floor()
	var landed := on_floor and not _was_floor
	_was_floor = on_floor
	_progress = -1.0
	_sweep = -1.0
	_reach = 0.0
	if force_anim != "":
		_pick_forced(p, delta, on_floor)
		return
	var cur := _base_name(anim)
	var base := "idle"
	var special: String = p.special_kind
	# A saber swing (SABLE, Brave IX) plays its slash by swing progress.
	var blade = _swinging(p)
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
	elif blade != null and not blade.get("low") == true \
			and _anims.has(PROGRESS_ANIMS.get(int(blade.swing), "")) and _slash_fits(p, int(blade.swing), on_floor):
		# The slash of this swing, frame by swing progress (_apply()).
		base = PROGRESS_ANIMS[int(blade.swing)]
		_progress = _swing_k(blade)
		if int(blade.swing) == SW_DASH:
			_reach = _thrust_reach(_progress)
	elif p.is_wall_sliding():
		base = "wall_slide"
	elif on_floor and (_field(p, "crouching", false) or (_mini == null and _field(p, "mini", false))) \
			and _anims.has("crouch"):
		# Crouching, or ducked in ECHO's small body (a partner that came in for ECHO
		# inside a crawl space; this character has no crawler sprite).
		base = "crouch"
		# Crouch slash (saber_attack.gd `low`): down on one knee, the blade swept round
		# flat along the floor, by swing progress.
		if blade != null and blade.get("low") == true and _anims.has("crouch_slash"):
			base = "crouch_slash"
			_progress = _swing_k(blade)
			_sweep = _sweep_angle_at(_progress)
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
	# 32-bit style transition clips: run / dash start, dash brake, landing. Decided on
	# the base animations: a shooting stance runs on its base's clock, and a dash slash
	# is part of the dash (no new push-off after it, the brake when it stops).
	var next := base
	var anims: Dictionary = _anims
	var dashing := cur in ["dash", "dash_start", "slash_dash"]
	if base == "dash" and not dashing and anims.has("dash_start"):
		next = "dash_start"
	elif base == "run" and cur in ["idle", "dash_end"] and anims.has("run_start"):
		next = "run_start"
	elif base == "idle" and dashing and on_floor and anims.has("dash_end"):
		next = "dash_end"
	elif base == "idle" and landed:
		next = "land"
	# Let a transition clip finish while what follows it is what we'd play anyway.
	if CLIPS.has(cur) and base in CLIPS[cur] and not _anim_done():
		next = cur
	# Shooting or holding a charge: the stance of the same animation, same clock.
	if _stance(p) and anims.has(next + SHOOT):
		next += SHOOT
	if next != anim:
		var was := cur
		_recover(was, next, on_floor)
		if _base_name(next) == cur:
			# Into or out of the shooting stance: same frames, keep the step.
			anim = next
			_anim_t += delta
		else:
			_play(next)
		if was == "crouch_slash" and _base_name(next) == "crouch":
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


## Starts the recovery when the animation goes from `was` (a base name; `anim` still the
## old one) to `next`: out of a slash into anything but a hit pose, from one combo cut
## into the next, out of a shooting stance (the weapon lowered, STANCE_BLEND; the legs
## are the base's already). A hit pose or a shooting stance cuts straight in, ending any
## recovery; a slash started on the floor cuts in above the hips while the feet step
## into its footing (SLASH_STEP_IN).
func _recover(was: String, next: String, on_floor: bool) -> void:
	if _rigdata.is_empty():
		return
	var shooting := anim.ends_with(SHOOT)
	if next in NO_WEAPON_ARM or (next.ends_with(SHOOT) and not shooting):
		_blend_len = 0.0
		return
	if RECOVER.has(next) and not RECOVER.has(was):
		_blend_len = 0.0
		if on_floor and next != "slash_air" and anim != "":
			_snapshot(SLASH_STEP_IN, Blend.LEGS)
		return
	if RECOVER.has(was) and next != was:
		_snapshot(CHAIN_BLEND if RECOVER.has(next) else float(RECOVER[was]))
	elif shooting and not next.ends_with(SHOOT):
		_snapshot(STANCE_BLEND, Blend.UPPER)


## Keeps every part's transform as drawn now; the next `len` seconds ease `kind` from it.
func _snapshot(len: float, kind := Blend.ALL) -> void:
	var n := _parts.size()
	_snap_xf.resize(n)
	_snap_pos.resize(n)
	_snap_rot.resize(n)
	_snap_scale.resize(n)
	_snap_skew.resize(n)
	_snap_on.resize(n)
	for i in n:
		var s := _parts[i]
		_snap_xf[i] = s.transform
		_snap_pos[i] = s.position
		_snap_rot[i] = s.rotation
		_snap_scale[i] = s.scale
		_snap_skew[i] = s.skew
		_snap_on[i] = 1 if s.visible else 0
	_blend_t = 0.0
	_blend_len = len
	_blend_kind = kind


## Whether the body can play a swing's slash animation: the air spin only in the air,
## the wall cut only on the wall, the ground cuts (combo, counter, dash) only on the
## floor. Landed mid-spin, stepped off a ledge mid-combo or off the wall, the body plays
## what it is doing and the sword arm keeps following the blade.
static func _slash_fits(p, swing: int, on_floor: bool) -> bool:
	match swing:
		SW_AIR:
			return not on_floor
		SW_WALL:
			return p.is_wall_sliding()
	return on_floor


## True while the shooting stance shows: IX shooting or charging (from the press to the
## release; not while the Brave blade swings), ECHO shooting in its own body. A shot
## timer inherited on a tag does not count (_inherited).
func _stance(p) -> bool:
	match _arm_name:
		"buster":
			var blade = _attack()
			if blade != null and int(blade.swing) != SW_NONE:
				return false
			if String(p.special_kind) != "":
				return false
			return _own_shot(p) or _field(p, "charging", false) or p.charge_level() > 0
		"pistol":
			return _own_shot(p) and not _field(p, "mini", false)
	return false


## The shoot timer runs for a shot this character fired.
func _own_shot(p) -> bool:
	return float(_field(p, "shoot_pose_timer", 0.0)) > 0.0 and not _inherited


## The saber attack (SABLE, Brave IX) while it swings, else null. A special started
## mid-swing (Brave Dive) pauses the swing: the special has the body, which plays its
## own jump, fall and landing with the arm put away, not the paused cut.
func _swinging(p):
	if not _arm_name in ["saber", "buster"]:
		return null
	var atk = _attack()
	if atk == null or atk.get("swing") == null or int(atk.swing) == SW_NONE or String(p.special_kind) != "":
		return null
	return atk


## Swing progress 0..1 of a saber attack.
static func _swing_k(atk) -> float:
	return clampf(float(atk.swing_t) / maxf(float(atk.swing_len), 0.001), 0.0, 1.0)


## Stage start (beam in, then "warp_in") and mission complete ("victory").
func _pick_forced(p, delta: float, on_floor: bool) -> void:
	_blend_len = 0.0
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
	if _progress >= 0.0 and (anim in PROGRESS_ANIMS.values() or anim == "crouch_slash"):
		# Slashes play by swing progress: frame i of n covers [i / n, (i + 1) / n).
		i = clampi(int(_progress * frames.size()), 0, frames.size() - 1)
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


## Recoil and charge tremor bookkeeping (before the pose is applied): a shot is seen as
## a jump of the shoot timer; its level is the charge held the frame before (IX), its
## hand the pistol ECHO fired.
func _motion(p, delta: float) -> void:
	_kick_t += delta
	if not _arm_name in ["buster", "pistol"]:
		return
	var st: float = float(_field(p, "shoot_pose_timer", 0.0))
	if st > _kick_prev + 0.01 and _stance(p):
		var blade = _attack() if _arm_name == "buster" else null
		if blade == null or int(blade.swing) == SW_NONE:
			_kick_t = 0.0
			_kick_level = clampi(_prev_charge, 0, 2) if _arm_name == "buster" else 0
			var atk = _attack() if _arm_name == "pistol" else null
			_kick_hand = int(atk.get("hand")) if atk != null and atk.get("hand") != null else 0
	_kick_prev = st


## How far into its recoil the body is (0 none .. 1 full kick): most of the way out on
## the frame the shot leaves (KICK_START), full the next, then easing back.
func _kick_amount() -> float:
	var len: float = KICK[_kick_level][0]
	if _kick_t >= len:
		return 0.0
	if _kick_t < KICK_RISE:
		return lerpf(KICK_START, 1.0, _kick_t / KICK_RISE)
	var u := (_kick_t - KICK_RISE) / (len - KICK_RISE)
	return 1.0 - u * u * (3.0 - 2.0 * u)


## Part rig: every part takes its transform from the frame's row; the weapon arm's
## parts are turned about the frame's near shoulder instead. On top, while attacking
## (see the header): the upper body's recoil kick and tremor, the head's aim, the far
## arm's grip, the crouch slash's flat sweep, ECHO's raised arm. Then a recovery eases
## the parts in from where they were (_blend_parts()).
func _apply_rig(is_mini: bool, armed: bool) -> void:
	var v := _wanted_variant()
	if v != _variant:
		_use_variant(v)
	armed = armed and not _arm_parts.is_empty()
	var pistol := armed and _arm_name == "pistol"
	var raised := pistol and _arm_angle < ARM_RAISED and _arm_fore >= 0
	var behind := pistol and _arm_angle < ARM_BEHIND_HEAD and not raised
	var p = player
	var stance: bool = armed and p != null and _stance(p) and frame < _cur.get("pelvis", []).size()
	# Gripping the weapon (not ECHO's own far pistol held out level), the far arm
	# crosses in front of the chest.
	var grip: bool = stance and not _far_parts.is_empty() \
			and not (_cur.far_arm.has("tip") and absf(_arm_angle) < LEVEL_AIM)
	if armed != _armed or behind != _arm_behind or grip != _far_front or raised != _raised:
		_armed = armed
		_arm_behind = behind
		_far_front = grip
		_raised = raised
		_reorder()
	var row: Array = _cur.frames[frame]
	var k := _texels
	_blend_w = _recovery(row)
	# Upper body: recoil (turned back about the pelvis, shifted back) and charge tremor.
	var body := Transform2D.IDENTITY
	var kick := _kick_amount() if stance else 0.0
	if stance:
		var kk: Array = KICK[_kick_level]
		var shift := Vector2(-float(kk[2]) * kick, 0.0)
		var charge: int = p.charge_level()
		if charge > 0:
			var n := float(Engine.get_process_frames())
			shift += Vector2(sin(n * 2.3), cos(n * 3.1)) * TREMOR[clampi(charge, 0, 2)]
		var pel := _anchor(_cur.pelvis)
		var turn := -float(kk[1]) * kick
		body = Transform2D(turn, pel + shift - pel.rotated(turn))
	# ECHO's arm raised straight up: where its forearm goes (_raise_of()).
	_raised = raised
	_raise_shift = Vector2.ZERO
	_raise_turn = 0.0
	if raised:
		var rs := raise_of(_cur, frame, base_frame(character, frame), _arm_angle)
		_raise_shift = rs[0]
		_raise_turn = rs[1]
	# Head: ECHO looks along its aim; aiming straight up it looks up past the raised arm,
	# its face moved out in front of it.
	var head := Transform2D.IDENTITY
	if pistol and _cur.has("neck"):
		var tilt := HEAD_RAISED if raised else clampf(_arm_angle * HEAD_AIM, HEAD_AIM_UP, HEAD_AIM_DOWN)
		var nk: Vector2 = body * _anchor(_cur.neck)
		head = Transform2D(tilt, nk - nk.rotated(tilt))
		if raised:
			head.origin.x += head_push(_cur, frame, base_frame(character, frame), _arm_angle)
	var far := stance and not _far_parts.is_empty()
	var far_index := {}
	if far:
		for fp in _far_parts:
			far_index[fp[0]] = true
	for i in _parts.size():
		var s := _parts[i]
		s.visible = not is_mini and (armed or _weapon_only[i] == 0) and not (armed and _arm_hide[i] == 1)
		if not s.visible or far_index.has(i):
			continue
		var e: Array = row[i]
		if _upper[i] == 1 and (body != Transform2D.IDENTITY or (_with_head[i] == 1 and head != Transform2D.IDENTITY)):
			var xf := Transform2D(float(e[2]), Vector2(e[0], e[1]))
			xf = body * xf
			if _with_head[i] == 1:
				xf = head * xf
			_place_part(i, xf.origin * k, xf.get_rotation(), e[3])
		else:
			_place_part(i, Vector2(e[0], e[1]) * k, e[2], e[3])
	if armed and not is_mini:
		_pose_weapon_arm(body, kick, far)
	_blend_parts()


## The weapon arm about the (kicked) near shoulder, the firing arm kicked up and back;
## ECHO's raised arm with its forearm moved back (_raise_shift, the upper arm turned to
## meet it); the far arm on the weapon.
func _pose_weapon_arm(body: Transform2D, kick: float, far: bool) -> void:
	var sh: Vector2 = body * _anchor(_cur.shoulder)
	var turn_body := body.get_rotation()
	var near_kick := kick if _kick_hand == 0 else 0.0
	var ang := _arm_angle + turn_body - float(KICK[_kick_level][3]) * near_kick
	var along := _reach - float(KICK[_kick_level][4]) * near_kick
	var arm_xf := Transform2D(ang, sh)
	if _sweep >= 0.0:
		arm_xf = _sweep_xf(sh, _sweep)
	for ap in _arm_parts:
		var local := Transform2D(float(ap[2]), (ap[1] as Vector2) + Vector2(along, 0.0))
		if _raised:
			if (ap[1] as Vector2).is_zero_approx():
				# The upper arm, turned about the shoulder onto the moved elbow.
				local = Transform2D(_raise_turn, Vector2.ZERO) * local
			else:
				local.origin += _raise_shift
		_place_xf(ap[0], arm_xf * local)
	var slide := Vector2(along, 0.0) + _raise_shift
	_drawn = {"shoulder": sh, "fist": arm_xf * (_fist_at + slide), "tip": arm_xf * (_tip_at + slide),
			"beam": arm_xf * (_fist_at + slide + Vector2(BEAM_LEN, 0.0))}
	if far:
		_pose_far_arm(body, sh, ang, kick, along)


## How far the recovery is (1: none running): eased out, fast at first and settling
## into the new pose. One whose torso would have to turn further than RECOVER_MAX_TURN
## (landing in the middle of the air spin) is dropped: the new pose cuts in.
func _recovery(row: Array) -> float:
	if _blend_len <= 0.0 or _blend_t >= _blend_len or _snap_on.size() != _parts.size():
		_blend_len = 0.0
		return 1.0
	if _blend_kind != Blend.LEGS and _torso_part >= 0 and _snap_on[_torso_part] == 1 \
			and absf(angle_difference(_snap_rot[_torso_part], float(row[_torso_part][2]))) > RECOVER_MAX_TURN:
		_blend_len = 0.0
		return 1.0
	var u := _blend_t / _blend_len
	return 1.0 - (1.0 - u) * (1.0 - u)


## Eases the parts as placed for this frame in from the recovery's snapshot (see
## PARENT_BONE): each part turns from its old angle towards its new one by _blend_w and
## sits where its eased parent carries it (its offset in the parent eased too), so no
## joint opens; then the legs step (_step_leg()). Parts that did not show when the
## recovery began, or that this recovery leaves alone (_blend_kind), cut in.
func _blend_parts() -> void:
	if _blend_w >= 1.0 or _snap_on.size() != _parts.size():
		return
	var n := _parts.size()
	var target: Array[Transform2D] = []
	target.resize(n)
	for i in n:
		target[i] = _parts[i].transform
	var drawn := target.duplicate()
	for i in _blend_order:
		var s := _parts[i]
		if not s.visible or _snap_on[i] == 0 or not _eases(i):
			continue
		var w := _blend_w
		var at: Vector2
		var up := _parent[i]
		if up >= 0 and _parts[up].visible and _snap_on[up] == 1:
			var now: Vector2 = target[up].affine_inverse() * target[i].origin
			var was: Vector2 = _snap_xf[up].affine_inverse() * _snap_xf[i].origin
			at = drawn[up] * was.lerp(now, w)
		else:
			at = _snap_pos[i].lerp(s.position, w)
		s.rotation = lerp_angle(_snap_rot[i], s.rotation, w)
		s.scale = _snap_scale[i].lerp(s.scale, w)
		s.skew = lerpf(_snap_skew[i], s.skew, w)
		s.position = at
		drawn[i] = s.transform
	if _blend_kind == Blend.UPPER:
		return
	# The foot that travels further steps first.
	var travel := []
	for leg in _legs:
		var b: int = leg[1]
		travel.append(absf((target[b] * _tips[b]).x - (_snap_xf[b] * _tips[b]).x) if _has_tip[b] == 1 else 0.0)
	var u := clampf(_blend_t / _blend_len, 0.0, 1.0)
	var stagger := _legs.size() == 2 and minf(travel[0], travel[1]) > STEP_MIN * _texels
	for li in _legs.size():
		var w := smoothstep(0.0, 1.0, u)
		if stagger:
			var span: Array = STEP_FIRST if travel[li] >= travel[1 - li] else STEP_SECOND
			w = smoothstep(float(span[0]), float(span[1]), u)
		_step_leg(_legs[li][0], _legs[li][1], target, drawn, w)


## Whether this recovery eases part `i` (_blend_kind: all, the legs only, all but them).
func _eases(i: int) -> bool:
	match _blend_kind:
		Blend.LEGS:
			return _upper[i] == 0
		Blend.UPPER:
			return _upper[i] == 1
	return true


## One leg of a recovery, `w` of the way: the ankle carried from where it stood to where
## it goes (lifted on the floor when it travels), the thigh and the boot put on it by
## two-bone IK from the eased hip, the knee bending to the side it bends in the new pose.
## A knee that bent clearly the other way when the recovery began (a drawing's own
## standing leg) crosses over to the new side over the first STEP_FLIP of the step, the
## foot kept from dipping under its path meanwhile. Legs without joint tips in the rig (older rigs) keep the joint
## easing of _blend_parts().
func _step_leg(t: int, b: int, target: Array[Transform2D], drawn: Array, w: float) -> void:
	var thigh := _parts[t]
	var boot := _parts[b]
	if _has_tip[b] == 0 or not (thigh.visible and boot.visible) or _snap_on[t] == 0 or _snap_on[b] == 0:
		return
	var hip_now: Vector2 = target[t].origin
	var knee_now: Vector2 = target[b].origin
	var ankle_now: Vector2 = target[b] * _tips[b]
	var hip_was: Vector2 = _snap_xf[t].origin
	var knee_was: Vector2 = _snap_xf[b].origin
	var ankle_was: Vector2 = _snap_xf[b] * _tips[b]
	var a := hip_now.distance_to(knee_now)
	var c := knee_now.distance_to(ankle_now)
	if a < 0.01 or c < 0.01:
		return
	# The knee's side of the hip-ankle line in both poses (units; a near straight leg,
	# within STEP_STRAIGHT, bends either way).
	var bend_now := (ankle_now - hip_now).normalized().cross(knee_now - hip_now) / _texels
	var bend_was := (ankle_was - hip_was).normalized().cross(knee_was - hip_was) / _texels
	var flip := signf(bend_now) != signf(bend_was) and minf(absf(bend_now), absf(bend_was)) > STEP_STRAIGHT
	var side := signf(bend_now if flip or absf(bend_now) >= absf(bend_was) else bend_was)
	var rest_thigh := (knee_now - hip_now).angle() - target[t].get_rotation()
	var hip: Vector2 = (drawn[t] as Transform2D).origin
	var ankle := ankle_was.lerp(ankle_now, w)
	var p = player
	var dx := absf(ankle_now.x - ankle_was.x) / _texels
	if p != null and p.is_on_floor() and dx > STEP_MIN:
		ankle.y -= minf((dx - STEP_MIN) * STEP_LIFT, STEP_LIFT_MAX) * _texels * sin(w * PI)
	var to := ankle - hip
	var d := clampf(to.length(), absf(a - c) + 0.01, a + c - 0.01)
	var dir := to.normalized() if to.length() > 0.001 else Vector2.DOWN
	var bend := acos(clampf((a * a + d * d - c * c) / (2.0 * a * d), -1.0, 1.0))
	var knee := hip + dir.rotated(bend * side) * a
	ankle = hip + dir * d
	var shin := ankle - knee
	if flip:
		# From the knee on its old side to the new one, straight across the hip-ankle line
		# (the leg straightens a little on the way rather than swinging the knee round).
		var old_knee := hip + dir.rotated(-bend * side) * a
		knee = old_knee.lerp(knee, smoothstep(0.0, STEP_FLIP, w))
		shin = (ankle - knee).normalized() * c
		# The swinging knee is not where the IK puts it: keep the foot from dipping under
		# its path (the boot turned to reach the path's height instead).
		var drop := ankle.y - knee.y
		if knee.y + shin.y > ankle.y and absf(drop) <= c:
			shin = Vector2((1.0 if ankle.x >= knee.x else -1.0) * sqrt(c * c - drop * drop), drop)
	thigh.rotation = (knee - hip).angle() - rest_thigh
	boot.position = knee
	boot.rotation = shin.angle() - ((ankle_now - knee_now).angle() - target[b].get_rotation())


## A frame anchor table entry ([x, y] per frame) as a Vector2.
func _anchor(table: Array) -> Vector2:
	var at: Array = table[frame]
	return Vector2(at[0], at[1])


## Puts part `i` by a world-unit transform of the rig (facing right): rotation only
## goes through _place_part (pixel-art grid snapping); a sweep's flattened transform is
## set as it is.
func _place_xf(i: int, xf: Transform2D) -> void:
	var sc := xf.get_scale()
	if absf(sc.x - 1.0) < 0.001 and absf(sc.y - 1.0) < 0.001 and absf(xf.get_skew()) < 0.001:
		_place_part(i, xf.origin * _texels, xf.get_rotation(), 1.0)
		return
	_parts[i].transform = Transform2D(xf.x, xf.y, xf.origin * _texels)


## The far arm while shooting: ECHO aiming level holds its own pistol out along the aim
## (and kicks when it fires); otherwise the far hand holds on by two-bone IK (_far_target)
## with the elbow on one side for good. `along`: how far the weapon arm is drawn out along
## itself (the kick pulls it back), so the hand stays on the weapon as it kicks.
func _pose_far_arm(body: Transform2D, near_sh: Vector2, near_ang: float, kick: float, along: float) -> void:
	var fa: Dictionary = _cur.far_arm
	var fsh: Vector2 = body * _anchor(_cur.far_shoulder)
	var upper: float = float(fa.upper)
	var fore: float = float(fa.fore)
	var elbow: Vector2
	var hand: Vector2
	if fa.has("tip") and absf(_arm_angle) < LEVEL_AIM:
		var far_kick := kick if _kick_hand == 1 else 0.0
		var held := _far_pistol(_cur, frame, _arm_angle)
		var a: float = _arm_angle + float(held[0]) + body.get_rotation() - float(KICK[_kick_level][3]) * far_kick
		var back: float = float(held[1]) + float(KICK[_kick_level][4]) * far_kick
		elbow = fsh + Vector2.RIGHT.rotated(a + float(fa.get("drop", 0.45))) * upper - Vector2.RIGHT.rotated(a) * back
		hand = elbow + Vector2.RIGHT.rotated(a) * fore
		_far_grip = Vector2(INF, INF)
	else:
		_far_grip = _far_target(fsh, near_sh, near_ang, along, upper, fore)
		var ik := two_bone(fsh, _far_grip, upper, fore, _far_bend)
		elbow = ik[0]
		hand = ik[1]
	for fp in _far_parts:
		var at: Vector2 = fsh if fp[1] == "shoulder" else elbow
		var to: Vector2 = elbow if fp[1] == "shoulder" else hand
		# Never pixel-snapped: the hand stays on what it holds.
		_place_part(fp[0], at * _texels, (to - at).angle() - float(fp[2]), 1.0, false)


## Where the far hand holds on (world units, facing right), for a far arm from `fsh`
## with bones `upper` and `fore`; sets _far_bend, the side its elbow bends to (two_bone()),
## one per kind of hold so it never flips over. The weapon's grip (rig far_arm.grip, turned
## and drawn out with the weapon arm), slid along the weapon (_far_slide_to()) when the
## stance or a kick puts it out of reach: too far, or too near the far shoulder (a kick
## swings IX's buster up through it). The hand keeps to the side of the shoulder the grip
## is on at rest and slides smoothly out along the weapon (at most GRIP_SLIDE towards the
## muzzle, back as far as the near shoulder), the elbow under or behind it. ECHO's raised
## arm is braced from the front near the elbow (BRACE_UP), lower down the upper arm when
## that is out of reach, the elbow dropping under the forearm; aiming diagonally down the
## far hand braces the near forearm from above near the wrist (BRACE_DOWN, nearer the
## elbow when out of reach), its elbow out in front. _far_slide: how far it slid (units
## along the weapon, or the brace's share of its arm).
func _far_target(fsh: Vector2, near_sh: Vector2, near_ang: float, along: float, upper: float, fore: float) -> Vector2:
	var fa: Dictionary = _cur.far_arm
	var lim := (upper + fore) * 0.97
	_far_slide = 0.0
	_far_bend = 1.0
	if _raised:
		# Up by the raised arm: the elbow drops under the forearm.
		_far_bend = -1.0
		var e: Vector2 = _arm_parts_offset(_arm_fore) + _raise_shift + Vector2(along, 0.0)
		var el := near_sh + e.rotated(near_ang)
		var out := (el - near_sh).orthogonal().normalized()
		if out.dot(fsh - near_sh) < 0.0:
			out = -out
		var at := float(BRACE_UP[0])
		var brace := near_sh.lerp(el, at) + out * float(BRACE_UP[1])
		while brace.distance_to(fsh) > lim and at > 0.3:
			at -= 0.05
			brace = near_sh.lerp(el, at) + out * float(BRACE_UP[1])
		_far_slide = float(BRACE_UP[0]) - at
		return brace
	if _arm_name == "pistol" and _arm_angle > LEVEL_AIM and _arm_angle < BRACE_DOWN_MAX:
		# Down below the far shoulder: the elbow out in front.
		_far_bend = -1.0
		var e: Vector2 = _arm_parts_offset(_arm_fore) + Vector2(along, 0.0)
		var el := near_sh + e.rotated(near_ang)
		var wr := near_sh + (Vector2(float(fa.grip[0]), e.y) + Vector2(along, 0.0)).rotated(near_ang)
		var out := (wr - el).orthogonal().normalized()
		if out.dot(fsh - el) < 0.0:
			out = -out
		var at := float(BRACE_DOWN[0])
		var brace := el.lerp(wr, at) + out * float(BRACE_DOWN[1])
		while brace.distance_to(fsh) > lim and at > 0.0:
			at = maxf(at - 0.05, 0.0)
			brace = el.lerp(wr, at) + out * float(BRACE_DOWN[1])
		_far_slide = float(BRACE_DOWN[0]) - at
		return brace
	# Along the weapon: from the shoulder to its muzzle (Ranger's rifle hangs low). How
	# near the shoulder it holds and on which stretch come from the stance at rest (no
	# kick, no tremor): the same all through a kick.
	var grip0 := _anchor(_cur.shoulder) + (Vector2(fa.grip[0], fa.grip[1]) + Vector2(_reach, 0.0)).rotated(_arm_angle)
	var rest := _far_rest(grip0 - _anchor(_cur.far_shoulder), _tip_at.normalized().rotated(_arm_angle), upper, fore)
	var dir := _tip_at.normalized().rotated(near_ang)
	var grip: Vector2 = near_sh + (Vector2(fa.grip[0], fa.grip[1]) + Vector2(along, 0.0)).rotated(near_ang)
	var back := maxf(GRIP_SLIDE, Vector2(fa.grip[0], fa.grip[1]).length() - 1.0)
	var s := _far_slide_to(grip - fsh, dir, rest[0], lim, -back, GRIP_SLIDE, rest[1])
	_far_slide = absf(s)
	return grip + dir * s


## How far along the weapon from its point nearest the far shoulder (u) a far hand holds
## at least, for a weapon passing `h` from the shoulder: `near` (the tightest fold) when
## it passes under the shoulder, less as it passes further off, none from 1.41 `near`
## off. Never inside `near` of the shoulder (u^2 + h^2 >= near^2), and smooth in h: a
## line passing nearly tangent to the `near` circle would swing its crossing point along
## the weapon fast; this eases the hand along instead.
static func _far_clear(h: float, near: float) -> float:
	return maxf(near - h * h / (2.0 * near), 0.0)


## A far hand's hold on the weapon at rest (no kick), for a grip at `g` from the far
## shoulder, the weapon along `dir`, the arm's bones `upper` and `fore`: [how near the
## shoulder it may hold (`near` of _far_clear()), its stretch (1: ahead of the weapon's
## point nearest the shoulder, -1: behind it)]. As near as the grip is at rest, so the
## hand is on the grip at rest, but never so near that the elbow comes out past the hand
## (a longer upper arm folded tighter than where the forearm stands square to the
## shoulder-hand line puts the elbow ahead of the hand) unless the stance itself holds
## that near, and never nearer than the arm folds. The stretch is the grip's own, the
## one ahead where the arm cannot fold that tight.
static func _far_rest(g: Vector2, dir: Vector2, upper: float, fore: float) -> Array:
	var p := g.dot(dir)
	var h := sqrt(maxf(g.length_squared() - p * p, 0.0))
	var square := sqrt(maxf(upper * upper - fore * fore, 0.0))
	# The `near` at which _far_clear() asks just this grip.
	var at_grip := (absf(p) + sqrt(p * p + 2.0 * h * h)) * 0.5
	var near := maxf(absf(upper - fore) + 0.1, minf(square, at_grip))
	return [near, -1 if p < 0.0 and -p >= _far_clear(h, near) else 1]


## The far hand's slide along the weapon (units from the grip, + towards the muzzle,
## within [lo, hi]) for a grip at `g` from the far shoulder, the weapon along `dir`, on
## stretch `side` (_far_rest()). Along the weapon from its point nearest the shoulder
## (u), the hand holds at the grip (u = g.dir), but at least _far_clear() out on its
## stretch and within `lim` of the shoulder. Continuous in the grip's place: through a
## kick the hold slides smoothly and never jumps across the shoulder.
static func _far_slide_to(g: Vector2, dir: Vector2, near: float, lim: float, lo: float, hi: float, side: int) -> float:
	var p := g.dot(dir)
	var h2 := maxf(g.length_squared() - p * p, 0.0)
	var u_in := _far_clear(sqrt(h2), near)
	var u_out := maxf(sqrt(maxf(lim * lim - h2, 0.0)), u_in)
	var u := clampf(p, u_in, u_out) if side > 0 else clampf(p, -u_out, -u_in)
	return clampf(u - p, lo, hi)


## A weapon arm part's offset from the shoulder at aim 0 (world units).
func _arm_parts_offset(i: int) -> Vector2:
	for ap in _arm_parts:
		if ap[0] == i:
			return ap[1]
	return Vector2.ZERO


## ECHO's arm aimed straight up (ARM_RAISED) on frame `f` of rig entry `r`, built on frame
## `base_f`, at aim `a` (facing right): [how far the forearm (and the pistol, its tip)
## moves in the arm's frame, how far the upper arm turns about the shoulder to meet it].
## The forearm's line goes to RAISE_BACK from the base frame's line (towards the back of
## the head), sideways only (the pistol as high as before); the upper arm turns onto the
## moved elbow (its end tucked under the forearm, at most half a unit).
static func raise_of(r: Dictionary, f: int, base_f: int, a: float) -> Array:
	var e := _elbow_of(r)
	var sh := Vector2(r.shoulder[f][0], r.shoulder[f][1])
	var sb := Vector2(r.shoulder[base_f][0], r.shoulder[base_f][1])
	var y := e.y + (sb - sh).dot(Vector2.DOWN.rotated(a)) + RAISE_BACK
	var moved := Vector2(e.x, y)
	return [moved - e, moved.angle() - e.angle()]


## The weapon arm's elbow (its forearm's pivot) from the shoulder at aim 0.
static func _elbow_of(r: Dictionary) -> Vector2:
	for ap in r.arm.parts:
		if ap.name == "n_fore":
			return Vector2(ap.x, ap.y)
	return Vector2.ZERO


## How far ECHO's head moves forward with the arm raised (raise_of()): until the neck is
## HEAD_CLEAR in front of the forearm's line, at most HEAD_RAISED_MAX.
static func head_push(r: Dictionary, f: int, base_f: int, a: float) -> float:
	var line: Vector2 = Vector2(r.shoulder[f][0], r.shoulder[f][1]) + (_elbow_of(r) + raise_of(r, f, base_f, a)[0]).rotated(a)
	return clampf(HEAD_CLEAR - (float(r.neck[f][0]) - line.x), 0.0, HEAD_RAISED_MAX)


## The frame a shooting stance's frame `f` is built on (the same frame for any other).
static func base_frame(id: String, f: int) -> int:
	if not _base_frames.has(id):
		var map := {}
		var anims: Dictionary = rig(id).get("anims", {})
		for name in anims:
			if String(name).ends_with(SHOOT) and anims.has(_base_name(name)):
				var sf: Array = anims[name].frames
				var bf: Array = anims[_base_name(name)].frames
				for i in mini(sf.size(), bf.size()):
					map[int(sf[i])] = int(bf[i])
		_base_frames[id] = map
	return int(_base_frames[id].get(f, f))


## ECHO's far pistol held out along the aim on frame `f` of rig entry `r`: [how much its
## arm turns off the aim so its barrel's line meets the near pistol's shot line where the
## straight arm's barrel would end (the far shoulder is lower or higher than the near
## one), at most 0.35 rad; how far the forearm and pistol are drawn back along that line
## (the elbow bent, behind the body) so the barrel ends FAR_LEAD past the near pistol's
## along the aim: there its shots leave (echo_attack.gd muzzle() keeps them within
## SPAWN_SLACK of the near pistol's), the flash on its muzzle. In the turned stance the
## far shoulder stands well ahead of the near one: held straight, the far barrel reached
## some 7 units past the near one, ahead of its shots].
static func _far_pistol(r: Dictionary, f: int, aim: float) -> Array:
	var fa: Dictionary = r.far_arm
	var ft := Vector2(fa.tip[0], fa.tip[1])
	var near_tip := Vector2(r.shoulder[f][0], r.shoulder[f][1]) + Vector2(r.arm.tip[0], r.arm.tip[1]).rotated(aim)
	var fsh := Vector2(r.far_shoulder[f][0], r.far_shoulder[f][1])
	var h := -(fsh - near_tip).dot(Vector2.DOWN.rotated(aim))
	var tilt := clampf(asin(clampf(h / ft.length(), -1.0, 1.0)) - ft.angle(), -0.35, 0.35)
	var ahead := (fsh + ft.rotated(aim + tilt) - near_tip).dot(Vector2.RIGHT.rotated(aim))
	return [tilt, maxf(ahead - FAR_LEAD, 0.0) / cos(tilt)]


## Two-bone IK: [elbow, hand] for a limb from `root` reaching for `target` with bones
## `a` and `b`, the elbow on side `side` of the root-hand line (+1: clockwise of it on
## screen, facing right: under a hand held out ahead, behind one held below; -1 the other
## way). An unreachable target is reached for. A side kept for good never flips the
## elbow over: it swings round with the hand, continuously.
static func two_bone(root: Vector2, target: Vector2, a: float, b: float, side := 1.0) -> Array:
	var to := target - root
	var dist := clampf(to.length(), absf(a - b) + 0.01, a + b - 0.01)
	var dir := to.normalized() if to.length() > 0.001 else Vector2.DOWN
	var at := acos(clampf((a * a + dist * dist - b * b) / (2.0 * a * dist), -1.0, 1.0))
	return [root + dir.rotated(at * signf(side)) * a, root + dir * dist]


## A point `r` out along the sword arm swept flat to `phi` (as _sweep_xf, unclamped).
static func _sweep_point(shoulder: Vector2, phi: float, r: float) -> Vector2:
	return shoulder + Vector2(r * cos(phi), r * sin(phi) * SWEEP_DEPTH).rotated(SWEEP_TILT)


## The sword arm swept flat round the floor (crouch slash) at sweep angle `phi` (PI =
## pointing back, 0 = ahead): a horizontal turn seen from the side, the arm's length
## foreshortened by cos(phi), the near side dipping SWEEP_DEPTH; laid SWEEP_TILT down.
static func _sweep_xf(shoulder: Vector2, phi: float) -> Transform2D:
	var c := cos(phi)
	if absf(c) < 0.06:
		c = 0.06 * (1.0 if c >= 0.0 else -1.0)
	var flat := Transform2D(Vector2(c, sin(phi) * SWEEP_DEPTH), Vector2(0.0, 1.0), Vector2.ZERO)
	return Transform2D(SWEEP_TILT, shoulder) * flat


## Puts part `i` with its pivot on `at` (texels of the rig group), turned by `rot` and
## scaled by `sc`. Pixel art keeps the texel grid of the old frame sheets: an almost
## unturned part is drawn unturned with its rect on whole texels (a recovery then eases
## it from there, _blend_parts()).
func _place_part(i: int, at: Vector2, rot: float, sc: float, snap := true) -> void:
	var s := _parts[i]
	if snap and _pixel and absf(rot) < PIXEL_SNAP_ROT and is_equal_approx(sc, 1.0):
		rot = 0.0
		at = (at - _pivots[i]).round() + _pivots[i]
	s.position = at
	s.rotation = rot
	s.scale = Vector2(sc, sc)
	s.skew = 0.0


## Look-dev and tests: poses frame `f` of the variant worn right now, with the weapon
## arm out at `angle` if `armed`, and returns how many part sprites show (0 without a
## rig). The next _process puts the animation back.
func pose_frame(f: int, armed := false, angle := 0.0) -> int:
	if _rigdata.is_empty():
		return 0
	frame = clampi(f, 0, int(_rigdata.frame_count) - 1)
	_arm_angle = angle
	_sweep = -1.0
	_reach = 0.0
	_blend_len = 0.0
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
## facing-right frame (0 = forward, + = downwards); the buster points forward, the
## Brave blade follows its swing like the saber.
func _arm_shown() -> bool:
	var p = player
	if p == null or _arm_name == "" or anim in NO_WEAPON_ARM:
		return false
	match _arm_name:
		"buster":
			_arm_angle = 0.0
			var blade = _swinging(p)
			if blade != null:
				_arm_angle = SWEEP_TILT if blade.get("low") == true else _swing_angle(blade)
				return true
			return _stance(p)
		"saber":
			var atk = _swinging(p)
			if atk == null:
				return false
			_arm_angle = SWEEP_TILT if atk.get("low") == true else _swing_angle(atk)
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
	return _swing_angle_at(int(atk.swing), _swing_k(atk))


## Blade angle of a swing at progress k (0..1), facing right (0 = forward, + = down):
## [start, end] per swing, eased by swing_ease() (a short pull back, a fast strike
## through the hit window, follow-through, held); the air slash turns 1.25 times with
## the somersault, the dash slash is a level thrust.
const SWING_ARC := {SW_COMBO2: [1.2, -1.9], SW_COMBO3: [-2.6, 1.5]}
const SWING_ARC_DEFAULT := [-2.1, 1.25]


static func _swing_angle_at(swing: int, k: float) -> float:
	match swing:
		SW_AIR:
			return -PI * 0.5 + (k - 0.06 * sin(k * TAU)) * TAU * 1.25
		SW_DASH:
			return 0.05
	var arc: Array = SWING_ARC.get(swing, SWING_ARC_DEFAULT)
	return lerpf(arc[0], arc[1], swing_ease(k))


## Swing easing (0 at the start, 1 at the end of the arc): anticipation pulls the blade
## a little back (k < 0.08), the strike is under way and trailing when the hitbox goes
## live (saber_attack.gd: 0.2..0.75) and covers most of the arc inside it,
## follow-through settles into the end (the body's slash animation winds up and
## recovers round it).
static func swing_ease(k: float) -> float:
	if k < 0.08:
		return -0.05 * sin(k / 0.08 * PI * 0.5)
	if k < 0.5:
		var u := (k - 0.08) / 0.42
		return lerpf(-0.05, 0.95, u * u * (3.0 - 2.0 * u))
	if k < 0.75:
		var u := (k - 0.5) / 0.25
		return lerpf(0.95, 1.0, 1.0 - (1.0 - u) * (1.0 - u))
	return 1.0


## Crouch slash: the sweep angle at progress k: wound up from behind the body
## (SWEEP_BACK) to beside it (SWEEP_FROM) by SWEEP_LIVE, gathering speed, then struck
## round the front to straight ahead by SWEEP_DONE, settling.
static func _sweep_angle_at(k: float) -> float:
	if k < SWEEP_LIVE:
		var w := k / SWEEP_LIVE
		return lerpf(SWEEP_BACK, SWEEP_FROM, w * w)
	var u := clampf((k - SWEEP_LIVE) / (SWEEP_DONE - SWEEP_LIVE), 0.0, 1.0)
	return SWEEP_FROM * (1.0 - u) * (1.0 - u)


## Dash slash: how far the sword arm is drawn back / thrust out along the blade.
static func _thrust_reach(k: float) -> float:
	if k < 0.12:
		return lerpf(0.0, THRUST_BACK, k / 0.12)
	if k < 0.3:
		var u := (k - 0.12) / 0.18
		return lerpf(THRUST_BACK, THRUST_OUT, u * u * (3.0 - 2.0 * u))
	return lerpf(THRUST_OUT, 0.0, smoothstep(0.6, 1.0, k))


## Sprite effects (art/fx): dash smoke, landing dust, wall sparks, muzzle flash,
## charge aura.
func _effects(p, delta: float, prev_anim: String) -> void:
	_fx_clock += delta
	var on_floor: bool = p.is_on_floor()
	# Decided on the base animations: the shooting stances and the dash slash raise the
	# same smoke and dust as what they are built on.
	var base := _base_name(anim)
	if base in ["dash", "dash_start", "slash_dash"] and on_floor and _fx_clock >= 0.07:
		_fx_clock = 0.0
		_spawn("dash_smoke", Vector2(-9.0 * _f, -6.0), true)
	elif p.is_wall_sliding() and _fx_clock >= 0.1:
		_fx_clock = 0.0
		_spawn("wall_spark", Vector2(-8.0 * _f, -10.0), true)
	if base == "land" and _base_name(prev_anim) != "land":
		_spawn("land_dust", Vector2(0, -5.0), true)
	if _arm_name == "buster":
		var st: float = p.shoot_pose_timer
		var blade = _attack()
		# A Brave blade swing sets the shoot timer too: no buster flash for it.
		if st > _prev_shoot + 0.01 and (blade == null or int(blade.swing) == SW_NONE):
			_spawn(ArmorFx.muzzle_strip(_family("arm"), _prev_charge), muzzle(), false, 24.0)
		_prev_shoot = st
	elif _arm_name == "pistol":
		var st: float = p.shoot_pose_timer
		var atk = _attack()
		if st > _prev_shoot + 0.01 and atk != null and not _field(p, "mini", false):
			# At the barrel of the pistol that fired (ECHO alternates them aiming level).
			var aim: Vector2 = atk.aim()
			var tip := pistol_tip(Vector2(aim.x * _f, aim.y), _kick_hand == 1)
			_spawn("muzzle_echo", Vector2(tip.x * _f, tip.y), false, 26.0)
		_prev_shoot = st
		var form: String = atk.form if atk != null else ""
		if form != _echo_form:
			_echo_form = form
			_form_t = 0.0
		else:
			_form_t += delta
	var charge: int = p.charge_level()
	_prev_charge = charge
	var aura_strip := ArmorFx.charge_strip(_family("arm"), charge) if charge > 0 else ""
	var hd_aura := HdFx.paints(aura_strip)
	_aura.visible = charge > 0 and not hd_aura
	_hd_aura.visible = charge > 0 and hd_aura
	if hd_aura:
		_hd_aura.strip = aura_strip
		_hd_aura.set_time(p.anim_time)
	elif charge > 0:
		_aura.texture = SpriteFx.strip(aura_strip)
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
## near shoulder plus the pistol arm's tip turned to the aim's angle. `far`: the far
## pistol's barrel end, held out level from the far shoulder (rig far_arm.tip, drawn
## back to just past the near one, _far_pistol(); the near one where the rig has none).
func pistol_tip(aim_right: Vector2, far := false) -> Vector2:
	if not _rigdata.is_empty():
		var r := _anchor_rig()
		var arm = r.arm
		if _arm_name != "pistol" or arm == null:
			return shoulder_right() + aim_right.normalized() * 12.0
		var fa = r.get("far_arm")
		if far and fa != null and fa.has("tip") and r.has("far_shoulder"):
			var fs: Array = r.far_shoulder[frame]
			var a := aim_right.angle()
			var held := _far_pistol(r, frame, a)
			var t: float = a + float(held[0])
			return Vector2(fs[0], fs[1]) + Vector2(fa.tip[0], fa.tip[1]).rotated(t) - Vector2.RIGHT.rotated(t) * float(held[1])
		var aim_a := aim_right.angle()
		var tip := Vector2(arm.tip[0], arm.tip[1])
		if aim_a < ARM_RAISED and not _elbow_of(r).is_zero_approx():
			# Straight up: from the raised pistol (_apply_rig()).
			tip += raise_of(r, frame, base_frame(character, frame), aim_a)[0]
		return shoulder_right() + tip.rotated(aim_a)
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
		# Not while a special pauses the swing (no trail left hanging over the dive).
		if _swinging(p) != null:
			if atk.get("low") == true and _sweep >= 0.0:
				_sweep_trail(atk)
			else:
				_saber_trail(atk)
			if character == "ix" and _armed:
				_brave_beam(atk)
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
	# On the fist as drawn (it trembles with the held charge).
	var at := _mirror(_drawn.tip) if _armed and not _rigdata.is_empty() else muzzle()
	# Charge light on the fist (HD kit): soft halo, a hot core, a flickering glint.
	var rr := 1.5 + (frame_n % 3) * 0.5
	HdDraw.glow(_front, at, rr * 3.2, cc, HdStyle.GLOW_SHOT * 0.7)
	HdDraw.disc(_front, at, rr, cc)
	HdDraw.disc(_front, at + Vector2(-0.3, -0.3), rr * 0.5, cc.lightened(0.7))
	if charge >= 2:
		HdDraw.star(_front, at, rr * 2.4, 0.4, Color(cc.lightened(0.6), 0.9), frame_n * 0.15)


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
## The leading edge follows the blade, which turns continuously: the crescent is centred
## on the blade's own line (it runs off the arm's line by the fist's offset; Brave IX's
## beam by two units), so the leading edge lies on the blade as drawn.
func _saber_trail(atk) -> void:
	var style := clampi(int(atk.style), 0, 2)
	var ramp: Array = ArmorFx.saber(style)
	var swing := int(atk.swing)
	var k: float = clampf(atk.swing_t / maxf(atk.swing_len, 0.001), 0.0, 1.0)
	var fade := 1.0 - smoothstep(0.7, 1.0, k)
	if swing == SW_DASH:
		_dash_thrust(_shoulder(), ramp, k, fade)
		return
	var c := _mirror(trail_centre())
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
	# The white edge along the blade stops where the blade is cut (under the feet).
	var edge := above_floor(c + d1 * (radius - width), c + d1 * radius)
	if not edge.is_empty():
		_front.draw_line((edge[0] as Vector2).round(), (edge[1] as Vector2).round(), Color(ramp[3], fade), 1.0)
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


## The centre of a slash crescent (facing right, local): the frame's shoulder moved
## across to the blade's line, so a leading edge drawn out from it at the blade's angle
## runs along the blade (SABLE's saber, Brave IX's beam) as drawn.
func trail_centre() -> Vector2:
	return shoulder_right() + Vector2(0.0, _fist_at.y).rotated(_arm_angle)


## [a0, a1, radius, width] of a slash crescent for the current blade angle, or []
## while the sweep is still too short (under 0.75 rad). a1 is the blade's own angle.
static func slash_arc(swing: int, style: int, blade_angle: float) -> Array:
	var g: Array = SLASH.get(swing, SLASH[1])
	var m: Array = STYLE_SHAPE[clampi(style, 0, 2)]
	var a1 := blade_angle
	var dir := -1.0 if swing == SW_COMBO2 else 1.0
	# Swept so far along the swing's direction (the anticipation pulls the blade back
	# past its start first: nothing to trail yet).
	var sweep := minf(g[2] * m[2], (a1 - _swing_angle_at(swing, 0.0)) * dir)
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


## Dash slash: a lunging thrust of light along the blade as drawn (thrust_wedge()),
## with speed streaks behind.
func _dash_thrust(c: Vector2, ramp: Array, k: float, fade: float) -> void:
	var wedge := thrust_wedge(k)
	var base := _mirror(wedge[0])
	var tip := _mirror(wedge[1])
	var dir := (tip - base).normalized()
	var nrm := Vector2(-dir.y, dir.x)
	_front.draw_colored_polygon(PackedVector2Array([base + nrm * 6.0, tip + dir * 4.0, base - nrm * 6.0]),
			Color(ramp[1], 0.2 * fade))
	_front.draw_colored_polygon(PackedVector2Array([base + nrm * 3.5, tip, base - nrm * 3.5]),
			Color(ramp[1], 0.6 * fade))
	_front.draw_colored_polygon(PackedVector2Array([base + nrm * 1.6, tip, base - nrm * 1.6]),
			Color(ramp[2], 0.9 * fade))
	_front.draw_line(base.round(), tip.round(), Color(ramp[3], fade), 1.0)
	_glint(_front, tip, 3.0, Color(ramp[3], fade))
	for i in 4:
		var y := -9.0 + i * 6.0
		_front.draw_line(c + _v(-4.0 - i * 3.0, y), c + _v(-22.0 - i * 5.0, y), Color(ramp[1], 0.5 * fade), 1.0)


## The dash slash's thrust wedge at swing progress `k` as drawn this frame, facing right
## (local): [base, tip], both on the blade's line as drawn, from just past the fist out
## beyond the point, running further out as the arm drives forward.
func thrust_wedge(k: float) -> Array:
	var fist: Vector2 = _drawn.fist
	var point: Vector2 = _drawn.tip
	var dir := (point - fist).normalized() if point.distance_to(fist) > 0.5 else Vector2.RIGHT
	return [fist + dir * 3.0, point + dir * (4.0 + 16.0 * minf(k * 3.0, 1.0))]


## A facing-right local point (the arm anchors in _drawn) with the facing applied.
func _mirror(v: Vector2) -> Vector2:
	return Vector2(v.x * _f, v.y)


## Crouch slash trail, drawn from sweep_trail_shapes() in the style's colours.
func _sweep_trail(atk) -> void:
	var ramp: Array = ArmorFx.saber(clampi(int(atk.style), 0, 2))
	for sh in sweep_trail_shapes(_swing_k(atk)):
		var col := Color(ramp[sh[2]], sh[3])
		var pts := PackedVector2Array()
		for q in sh[1]:
			pts.append(_mirror(q))
		match int(sh[0]):
			0:
				_front.draw_colored_polygon(pts, col)
			1:
				_front.draw_polyline(pts, col, 1.0)
			2:
				_glint(_front, pts[0], 2.5, col)


## The crouch slash's trail at swing progress `k` as drawn this frame, facing right
## (local): [[kind (0 band, 1 line, 2 glint), points, ramp index, alpha], ...]. The band
## the blade sweeps flat round the floor (the lower half of a flattened ring at the
## blade's height, _sweep_xf) from its tail to the blade, bright at the blade, its
## leading edge on the blade as drawn (the ring is centred on the blade's line, which runs
## off the arm's by the fist's offset), its tail no further round than beside the body
## (SWEEP_FROM), so the band stays in front of it where the hitbox is. As the blade comes
## round ahead (SKIM) the leading edge carries on along the floor, a skim of light running
## out to the hitbox's front edge (saber_attack.gd LOW_BOX), so what is drawn is what
## hits. Nothing while the blade winds up.
func sweep_trail_shapes(k: float) -> Array:
	var out := []
	if _sweep < 0.0:
		return out
	var fade := 1.0 - smoothstep(0.7, 1.0, k)
	var c: Vector2 = _drawn.shoulder + Vector2(0.0, _fist_at.y).rotated(SWEEP_TILT)
	# Out to the saber's point, or the end of Brave IX's beam, along the blade's line.
	var r_out := (_fist_at.x + BEAM_LEN if character == "ix" else _tip_at.x) + 3.0
	var r_in := _fist_at.x + 2.0
	var bands := [[r_out + 3.0, r_in - 2.0, 1, 0.16], [r_out, r_in, 0, 0.6],
			[r_out - 1.0, lerpf(r_in, r_out, 0.4), 1, 0.85], [r_out - 1.0, lerpf(r_out, r_in, 0.25), 2, 0.9]]
	# From beside the body (its tail never further round than where the strike starts)
	# to the blade.
	var a1 := _sweep
	var a0 := minf(SWEEP_FROM, a1 + 2.6)
	if a0 - a1 >= 0.35:
		for b in bands:
			out.append([0, _sweep_band(c, a0, a1, b[0], b[1]), b[2], b[3] * fade])
		var rim := PackedVector2Array()
		for i in 13:
			rim.append(_sweep_point(c, lerpf(a0 + (a1 - a0) * 0.2, a1, i / 12.0), r_out))
		out.append([1, rim, 3, 0.95 * fade])
	var run := smoothstep(float(SKIM[0]), float(SKIM[1]), k)
	if run > 0.0:
		# The skim: a wedge of light lying on the floor (in the hitbox's height), thick at
		# the leading edge's end, its white rim running on along the floor from the band's
		# out to the hitbox's front edge.
		var lead := _sweep_point(c, a1, r_out)
		var front: float = SaberAttack.LOW_BOX[1].x + SaberAttack.LOW_BOX[0].x * 0.5
		var y := -0.6
		var bx := maxf(lead.x - 8.0, 0.0)
		var ex := maxf(lerpf(lead.x, front - 3.0, run), bx + 1.0)
		out.append([0, PackedVector2Array([Vector2(bx, y - 6.0), Vector2(ex + 3.0, y), Vector2(bx, y + 0.6)]), 1, 0.22 * fade])
		out.append([0, PackedVector2Array([Vector2(bx, y - 4.2), Vector2(ex, y), Vector2(bx, y)]), 0, 0.6 * fade])
		out.append([0, PackedVector2Array([Vector2(bx, y - 3.0), Vector2(ex - 2.0, y), Vector2(bx, y)]), 1, 0.85 * fade])
		out.append([0, PackedVector2Array([Vector2(bx, y - 1.6), Vector2(ex - 5.0, y), Vector2(bx, y)]), 2, 0.9 * fade])
		out.append([1, PackedVector2Array([Vector2(bx, y), Vector2(ex, y)]), 3, 0.95 * fade])
		if run < 1.0:
			out.append([2, PackedVector2Array([Vector2(ex, y - 1.0)]), 3, fade])
	# A glint on the blade's point (the end of Brave IX's beam).
	out.append([2, PackedVector2Array([_drawn.beam if character == "ix" else _drawn.tip]), 3, fade])
	return out


## Polygon of the swept band between radii r_in and r_out from sweep angle a0 to a1,
## tapering to the tail like the crescents (facing right).
static func _sweep_band(sh: Vector2, a0: float, a1: float, r_out: float, r_in: float) -> PackedVector2Array:
	var outer := PackedVector2Array()
	var inner := PackedVector2Array()
	var n := 16
	for i in n + 1:
		var t := float(i) / n
		var a := lerpf(a0, a1, t)
		outer.append(_sweep_point(sh, a, r_out))
		inner.append(_sweep_point(sh, a, lerpf(r_out - 1.0, r_in, 0.2 + 0.8 * t)))
	inner.reverse()
	outer.append_array(inner)
	return outer


## Brave IX's beam saber: a blade of light from the fist along the arm as drawn (also
## swept flat in the crouch slash), glow, body and white core. Cut where the figure is
## (CLIP_BELOW under the feet), like SABLE's drawn blade.
func _brave_beam(atk) -> void:
	var ramp: Array = ArmorFx.saber(int(atk.style))
	var cut := above_floor(_mirror(_drawn.fist), _mirror(_drawn.beam), float(BEAM_W[0]) * 0.6)
	if cut.is_empty():
		return
	var root: Vector2 = cut[0]
	var tip: Vector2 = cut[1]
	if root.distance_to(tip) < 1.0:
		return
	var dir := (tip - root).normalized()
	var nrm := Vector2(-dir.y, dir.x)
	for i in 3:
		var w: float = BEAM_W[i]
		var col: Color = [Color(ramp[1], 0.35), Color(ramp[2], 0.85), Color(ramp[3], 1.0)][i]
		_front.draw_colored_polygon(PackedVector2Array([root + nrm * w * 0.7, tip - dir * w + nrm * w * 0.5,
				tip + dir * w * 0.6, tip - dir * w - nrm * w * 0.5, root - nrm * w * 0.7]), col)
	_glint(_front, root, 1.5, Color(ramp[3], 0.9))


## The segment a -> b (local) cut where the figure is cut, CLIP_BELOW under the feet
## (less `margin` for a shape drawn round it): [a, b'] or [] when it starts below.
static func above_floor(a: Vector2, b: Vector2, margin := 0.0) -> Array:
	var y := CLIP_BELOW - margin
	if a.y >= y:
		return []
	if b.y > y:
		b = a + (b - a) * ((y - a.y) / (b.y - a.y))
	return [a, b]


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
