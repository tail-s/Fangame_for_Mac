extends CharacterBody2D
## Player body shared by the whole party (GDD v0.2 §6, original characters):
##   IX    — buster, armor parts, special weapons
##   SABLE — saber, three styles, parry          (scripts/player/saber_attack.gd)
##   ECHO  — rapid aimed fire, hover, copy forms   (scripts/player/echo_attack.gd)
## Two characters sortie; Tag swaps them in place. A swap right after landing a
## hit triggers a tag combo strike. A character at 0 HP drops out and the partner
## takes over; the run fails only when both are down (or on pits / spikes).
##
## Movement: run, variable jump, dash, dash jump, wall slide, wall kick.
## Getting hit (take_damage): a LIGHT hit is a short flinch, a HEAVY one throws the
## character in an arc, onto the ground and back up (Hurt phases); both give
## invincibility that outlasts the loss of control.
## IX's worn armor set changes `stats` through apply_armor() (armor_data.gd).
## Units are pixels and seconds at 60 Hz; the origin is at the feet.

const Autoloads = preload("res://scripts/core/autoloads.gd")

signal hp_changed(hp: int, max_hp: int)
signal core_changed(core: float, core_max: float)
signal character_changed(id: String)
signal notice(text: String)
signal died

const Layers = preload("res://scripts/core/layers.gd")
const ArmorData = preload("res://scripts/armor/armor_data.gd")
const PlayerShot = preload("res://scripts/combat/player_shot.gd")
const WeaponShot = preload("res://scripts/combat/weapon_shot.gd")
const Shockwave = preload("res://scripts/combat/shockwave.gd")
const ArmorFx = preload("res://scripts/fx/armor_fx.gd")
const SpriteVisual = preload("res://scripts/player/sprite_visual.gd")
const SaberAttack = preload("res://scripts/player/saber_attack.gd")
const EchoAttack = preload("res://scripts/player/echo_attack.gd")
const Explosion = preload("res://scripts/fx/explosion.gd")
const SpriteFx = preload("res://scripts/fx/sprite_fx.gd")

enum State { NORMAL, DASH, WALL_SLIDE, HURT, SPECIAL, DEAD, FROZEN }
## Strength of a hit. AUTO lets the HP it takes decide (`heavy_damage`); a damage
## source can force LIGHT or HEAVY (hit_strength_of()).
enum Hit { AUTO = -1, LIGHT, HEAVY }
## What State.HURT is doing: FLINCH is a light hit; a heavy hit runs
## KNOCKBACK (thrown through the air) -> DOWN (on the ground) -> GETUP.
enum Hurt { NONE, FLINCH, KNOCKBACK, DOWN, GETUP }

const CHARACTERS := {
	"ix": {"name": "IX", "walk": 1.0, "dash": 1.0, "hover": 0.0},
	"sable": {"name": "SABLE", "walk": 1.07, "dash": 1.06, "hover": 0.0},
	"echo": {"name": "ECHO", "walk": 1.0, "dash": 1.0, "hover": 0.6},
}
const BODY_SIZE := Vector2(12, 26)
const MINI_SIZE := Vector2(10, 12)
const MUZZLE := Vector2(13, -15)
const CORE_MAX := 100.0
const SPREAD_ANGLE := 0.26
const TAG_WINDOW := 0.6
## Heavy hits scale their throw with the HP lost up to this much.
const KNOCK_DAMAGE_CAP := 8
## Seconds the figure flashes white when a hit lands (sprite_visual.gd).
const HIT_FLASH := 0.12
## Room (px) the lying pose needs behind the body. Without it (a wall, or the edge of
## the floor) the thrown body ends up slumped sitting instead (hurt_anim()).
const LIE_ROOM := 16.0
## Braking of a thrown body that skids along the ground (px/s^2).
const KNOCK_BRAKE := 900.0
## Shortest time on the ground (lying + getting up) after a long fall, in seconds.
const KNOCK_MIN_GROUND := 0.2
## Least speed (px/s) of a thrown body that came down on the very edge of a ledge, so
## it slips off instead of lying half over the drop.
const KNOCK_SLIP := 40.0
## A damage zone throws sideways only when its middle line is at least this far (px)
## to one side of the body (_zone_from_x()).
const ZONE_SIDE := 2.0
const SWAP_COOLDOWN := 1.0
## [size, offset facing right] of the strike area per special; the effects drawn round
## IX (sprite_visual.gd) fill about this much.
const SPECIAL_BOX := {
	"overdrive": [Vector2(46, 40), Vector2(10, -20)], "drive": [Vector2(46, 40), Vector2(10, -20)],
	"tag_strike": [Vector2(40, 36), Vector2(8, -18)], "nova": [Vector2(56, 64), Vector2(4, -24)],
	"skybreaker": [Vector2(36, 60), Vector2(0, -26)], "dive": [Vector2(36, 60), Vector2(0, -26)],
}

@export_group("Run & Jump")
@export var walk_speed := 90.0
@export var gravity := 900.0
@export var jump_velocity := 330.0
## Upward speed kept when jump is released early (variable jump height).
@export var jump_cut_velocity := 90.0
@export var max_fall_speed := 330.0
@export var coyote_time := 0.08
@export var jump_buffer_time := 0.1

@export_group("Dash")
@export var dash_speed := 210.0
@export var dash_time := 0.36
@export var air_dash_time := 0.26

@export_group("Wall")
@export var wall_slide_speed := 60.0
@export var wall_kick_speed := 90.0
## Horizontal input is ignored this long after a wall kick.
@export var wall_kick_lock := 0.12
@export var wall_probe := 2.0

@export_group("Air armor")
@export var flight_speed := 80.0
## Core gauge spent per second of flight.
@export var flight_cost := 110.0
@export var glide_fall_speed := 40.0

@export_group("Combat")
@export var max_hp := 16
## Light hit: seconds of flinch without control.
@export var hurt_time := 0.25
## Invincibility after a light hit, counted from the hit: the flinch plus 1.2 s with
## control back.
@export var invuln_time := 1.45
## A hit that takes at least this much HP (after armor and difficulty scaling) is
## HEAVY unless its source says otherwise. 4, not 3: a 2-damage crawler stays a light
## hit on Hard (x1.5), and a boss's plain 3-damage touch only throws when the boss
## marks the attack (rush, slam) or the damage is scaled up (Hard, Boost armor).
@export var heavy_damage := 4
## Light hit: push away from the source (px/s, braked to a stop within the flinch).
@export var flinch_push := 70.0
## Heavy hit: launch speed away from the source, plus `knock_per_damage` for every HP
## lost (up to KNOCK_DAMAGE_CAP), and the upward speed of the arc.
@export var knock_speed := 84.0
@export var knock_per_damage := 5.0
@export var knock_up := 170.0
## Longest tumble: after this long in the air (knocked off a ledge, low gravity)
## control comes back in mid-air instead of on the ground.
@export var knock_air_time := 0.6
## Heavy hit: seconds lying on the ground, then seconds getting up. A fresh jump or
## dash press during the get-up skips the rest of it.
@export var down_time := 0.16
@export var getup_time := 0.22
## Longest heavy-hit reaction that ends on the ground, from the hit to control back.
## On flat ground it is shorter (about 0.77 s); after a longer fall the time lying
## and getting up shrinks to fit (never under KNOCK_MIN_GROUND).
@export var knock_max_time := 0.8
## Invincibility left at the moment control returns after a heavy hit.
@export var heavy_invuln_time := 1.5
## Defense armor braced against a heavy hit: slide speed (px/s) instead of a knockdown.
@export var brace_push := 90.0
@export var charge_lv1_time := 0.45
@export var charge_lv2_time := 1.3
@export var max_small_shots := 3

@export_group("Specials")
@export var overdrive_speed := 420.0
@export var overdrive_time := 0.5
@export var special_damage := 4
@export var skybreaker_speed := 540.0

var state := State.NORMAL
var facing := 1
var hp := 0
var core := 50.0
## Falling below this y kills the player (set by the stage).
var kill_y := INF
## The stage (level.gd) for tile zones: water, low gravity, lifts, ice. Optional.
var env = null
## IX's armor set (ArmorData.ARMORS); SABLE / ECHO always use the neutral stats.
var armor := "neutral"
var stats := ArmorData.compute("neutral")
## Brave armor: IX's beam saber (a SaberAttack in IX mode), made on first use.
var _blade = null
## Defense armor HEX BARRIER: seconds left (blocks all damage and enemy shots).
var barrier_timer := 0.0
## Boost armor rapid fire clock.
var _rapid_t := 0.0

# Party ------------------------------------------------------------------------
var party: Array = []  # [{"id": String, "hp": int, "max_hp": int}]
var active := 0
var character := "ix"
## Attack module of SABLE / ECHO (null for IX, whose buster lives here).
var attack = null
var swap_cooldown := 0.0
var last_hit_time := -10.0
var mini := false

# IX special weapons -------------------------------------------------------------
var weapons: Array = ["buster"]
var weapon_index := 0
var weapon_energy := {}

# Input: held states, read from Input or set directly by tests (`scripted`).
# Press edges are derived once per physics frame. Buttons start as "held" so a
# press that opened the stage from a menu does not also jump or shoot.
var scripted := false
## Debug only (screenshot tour): ignore damage and death.
var god_mode := false
var control_lock := 0.0
## Difficulty option: damage taken is multiplied by this (Game.damage_taken_mult()).
var damage_taken_mult := 1.0
var in_dir := 0
var in_up := false
var in_down := false
## Down held on the ground: a deep squat that stops walking, shrinks the hurtbox and
## lets IX / ECHO shoot low (their shots reach the floor, so small enemies are hit).
var crouching := false
var in_jump := false
var in_shoot := false
var in_dash := false
var in_special := false
var in_tag := false
var in_wprev := false
var in_wnext := false
var jump_pressed := false
var shoot_pressed := false
var dash_pressed := false
var special_pressed := false
var tag_pressed := false
var wprev_pressed := false
var wnext_pressed := false
var _prev := {"jump": true, "shoot": true, "dash": true, "special": true, "tag": true,
		"wprev": true, "wnext": true}

var coyote_timer := 0.0
var jump_buffer_timer := 0.0
var dash_timer := 0.0
var dash_dir := 1
## True while airborne after a dash jump / dash wall kick: air speed = dash speed.
var dash_momentum := false
var air_dashing := false
var air_dashes_left := 0
var dash_chain_left := 0
var flying := false
var gliding := false
var hovering := false
var hover_left := 0.0
var wall_lock_timer := 0.0
## -1 = wall on the left, 1 = wall on the right, 0 = none.
var wall_dir := 0
## State.HURT: the phase it is in and that phase's clock (counts down; KNOCKBACK
## counts the air time up).
var hurt_phase := Hurt.NONE
var hurt_timer := 0.0
## Heavy hit: seconds since it landed, and how much of down_time / getup_time is
## played (1 = all of it; less after a long fall, see knock_max_time).
var hurt_clock := 0.0
var hurt_scale := 1.0
## Heavy hit: no room for the tumbling / lying poses. Set when the flying body runs
## into a wall, and decided once more when it lands (a wall or the edge of the floor
## within LIE_ROOM behind it): hurt_anim() then shows it upright and slumped sitting.
var hurt_tight := false
## Light hit: the side the flinching figure is turned to (the source), or 0. Only the
## look changes (visual_facing()); `facing` stays as the player left it.
var flinch_face := 0
var invuln_timer := 0.0
## The invincibility running now comes from a hit or a KO hand-over: the figure
## blinks (sprite_visual.gd). False during the short windows after a tag, a special
## or a parry, which do not blink.
var hit_blink := false
## Strength of the last hit that got through (Hit.LIGHT / Hit.HEAVY), for tests and HUD.
var last_hit := Hit.LIGHT
## Seconds left of the white hit flash.
var hit_flash := 0.0
## Defense armor: what is left of the slide from a braced heavy hit (px/s, signed).
var _brace := 0.0
var charging := false
var charge_time := 0.0
var shoot_pose_timer := 0.0
var anim_time := 0.0
var special_kind := ""
var special_timer := 0.0
var special_phase := 0

var hurtbox: Area2D
## Strike area of the rush / dive / nova specials (bigger than the body, SPECIAL_BOX).
var special_box: Area2D
var _special_shape: CollisionShape2D
var visual: Node2D

var _visuals := {}
var _modules := {}
var _body_shape: CollisionShape2D
var _hurt_shape: CollisionShape2D
var _dual_granted := false
var _hits := {}  # enemies already struck by the current dash / special
var _core_shown := -1
var _regen_clock := 0.0
var _zone := ""
var _on_ice := false


func _ready() -> void:
	add_to_group("player")
	collision_layer = Layers.PLAYER
	# One-way catwalks (level.gd '-', E5) are floor from above.
	collision_mask = Layers.WORLD | Layers.PLATFORM
	floor_snap_length = 4.0
	_body_shape = _rect_shape(BODY_SIZE, Vector2(0, -BODY_SIZE.y / 2.0))
	add_child(_body_shape)

	hurtbox = Area2D.new()
	hurtbox.collision_layer = 0
	hurtbox.collision_mask = Layers.ENEMY | Layers.ENEMY_SHOT | Layers.HAZARD
	hurtbox.monitorable = false
	_hurt_shape = _rect_shape(BODY_SIZE - Vector2(4, 6), Vector2(0, -BODY_SIZE.y / 2.0 - 1.0))
	hurtbox.add_child(_hurt_shape)
	add_child(hurtbox)

	special_box = Area2D.new()
	special_box.collision_layer = 0
	special_box.collision_mask = Layers.ENEMY
	special_box.monitorable = false
	_special_shape = _rect_shape(BODY_SIZE, Vector2(0, -BODY_SIZE.y / 2.0))
	special_box.add_child(_special_shape)
	add_child(special_box)

	refill_weapons()
	if party.is_empty():
		setup_party(["ix"], max_hp)


func _physics_process(delta: float) -> void:
	anim_time += delta
	_read_input(delta)
	_tick_timers(delta)
	match state:
		State.DEAD, State.FROZEN:
			return
		State.HURT:
			_process_hurt(delta)
			# Knocked down: the partner can tag in as soon as the body is on the ground
			# (a rescue: see swap()).
			if state == State.HURT and tag_pressed and can_swap():
				swap()
		State.SPECIAL:
			_process_special(delta)
		_:
			if mini and character != "echo":
				# Came in for ECHO inside a crawl space (_leave_character()): stands up
				# at the first spot with headroom.
				set_mini(false)
			_process_move(delta)
			_process_attack(delta)
			if tag_pressed and can_swap():
				swap()
	_regen_core(delta)
	_regen_partner(delta)
	var braced := _brace != 0.0
	if braced:
		# Defense armor braced against a heavy hit: it slides back but keeps control.
		move_and_collide(Vector2(_brace * delta, 0.0))
		_brace = move_toward(_brace, 0.0, brace_push * 4.0 * delta)
	var was_floor := is_on_floor()
	var fall_speed := velocity.y
	move_and_slide()
	if not was_floor and is_on_floor() and fall_speed > 150.0 and state != State.DEAD:
		Autoloads.sfx("land")
	if state == State.SPECIAL:
		_special_after_move()
	elif state == State.HURT or braced:
		_keep_in_level()
	if global_position.y > kill_y:
		die()
		return
	_check_damage()


# --- party ------------------------------------------------------------------------

## Sets the sortie (1-2 character ids) with full HP and activates the first.
func setup_party(ids: Array, hp_max: int) -> void:
	party = []
	for id in ids:
		party.append({"id": id, "hp": hp_max, "max_hp": hp_max})
	max_hp = hp_max
	_activate(0)


func character_name(id := "") -> String:
	return CHARACTERS[id if id != "" else character].name


## The benched partner as {"id", "hp", "max_hp"}, or null when solo.
func partner():
	return party[1 - active] if party.size() > 1 else null


## Tag is open while moving freely, and also while knocked down on the ground
## (the partner jumps in for the downed character).
func can_swap() -> bool:
	return party.size() > 1 and swap_cooldown <= 0.0 and party[1 - active].hp > 0 \
			and (state in [State.NORMAL, State.DASH, State.WALL_SLIDE] or is_down()) and not mini


## Tags the partner in. From a knockdown it is a rescue: the partner skips the rest of
## the get-up but comes in like after any tag — the short tag invincibility instead of
## the downed character's long one, and no TAG COMBO.
func swap() -> void:
	var rescue := is_down()
	var combo := anim_time - last_hit_time < TAG_WINDOW and not rescue
	party[active].hp = hp
	_leave_character()
	_activate(1 - active)
	swap_cooldown = SWAP_COOLDOWN
	if rescue:
		invuln_timer = 0.3
		hit_blink = false
	else:
		invuln_timer = maxf(invuln_timer, 0.3)
	_puff(Color("3de0ee"))
	Autoloads.sfx("tag")
	if combo:
		last_hit_time = -10.0
		_start_special("tag_strike")
		notice.emit("TAG COMBO!")


## Called by attacks of the active character when they connect.
func register_hit() -> void:
	last_hit_time = anim_time


## ECHO's copy shot destroyed an enemy that carries copy data.
func on_copy_kill(kind) -> void:
	if character == "echo" and attack != null and typeof(kind) == TYPE_STRING and kind != "":
		attack.on_copy_kill(kind)
		notice.emit("COPY DATA: %s — V로 변신" % attack.COPY_NAMES[kind])


func _activate(i: int) -> void:
	active = i
	var c: Dictionary = party[i]
	character = c.id
	hp = c.hp
	max_hp = c.max_hp
	for id in _visuals:
		_visuals[id].visible = false
	visual = _visual_for(character)
	visual.visible = true
	attack = _module_for(character)
	_recompute_stats()
	# After the stat switch (F7): a tag out of Ultimate IX gives the partner its own
	# hover, not IX's.
	hover_left = _hover_time()
	hp_changed.emit(hp, max_hp)
	character_changed.emit(character)
	_refresh_reveal()


func _leave_character() -> void:
	charging = false
	charge_time = 0.0
	flying = false
	hovering = false
	gliding = false
	if state == State.DASH:
		air_dashing = false
		state = State.NORMAL
	if state == State.HURT:
		state = State.NORMAL
		hurt_phase = Hurt.NONE
	_set_crouch(false)
	if attack != null:
		attack.deactivate()
	if mini:
		# ECHO goes down in its crawler form: the form ends with it, the partner comes
		# in full size. Inside a crawl space there is no room for that: the partner
		# stays ducked in the small body (it can crawl on) until there is headroom
		# (_physics_process()).
		if attack != null and attack.has_method("drop_form"):
			attack.drop_form()
		set_mini(false)


func _visual_for(id: String) -> Node2D:
	if not _visuals.has(id):
		var v: Node2D = SpriteVisual.new()
		v.player = self
		v.character = id
		add_child(v)
		_visuals[id] = v
		if id == "ix":
			_sync_ix_visual()
	return _visuals[id]


func _module_for(id: String):
	if id == "ix":
		return _ix_attack()
	if not _modules.has(id):
		_modules[id] = SaberAttack.new(self) if id == "sable" else EchoAttack.new(self)
	return _modules[id]


func _regen_partner(delta: float) -> void:
	swap_cooldown = maxf(swap_cooldown - delta, 0.0)
	var mate = partner()
	if mate == null or mate.hp <= 0 or mate.hp >= mate.max_hp:
		return
	_regen_clock += delta
	if _regen_clock >= 2.0:
		_regen_clock = 0.0
		mate.hp += 1


# --- public API -------------------------------------------------------------------

## Equips an armor set (IX only; see ArmorData) and applies its stats.
func apply_armor(id: String) -> void:
	if armor == "brave" and id != "brave" and _blade != null and attack == _blade:
		_blade.deactivate()
		attack = null
	armor = id
	_recompute_stats()
	_sync_ix_visual()
	if character == "ix":
		attack = _ix_attack()


## Armor family for effect colours: IX's armor, "neutral" for SABLE / ECHO.
func armor_family(_slot := "") -> String:
	return armor if character == "ix" else "neutral"


func _sync_ix_visual() -> void:
	if _visuals.has("ix"):
		_visuals["ix"].part_armor = ArmorData.set_loadout(armor)


## IX's attack module: the beam saber in the Brave armor, otherwise none (buster).
func _ix_attack():
	if armor != "brave":
		return null
	if _blade == null:
		_blade = SaberAttack.new(self)
		_blade.ix_mode = true
	return _blade


func set_core(value: float) -> void:
	core = clampf(value, 0.0, CORE_MAX)
	if int(core) != _core_shown:
		_core_shown = int(core)
		core_changed.emit(core, CORE_MAX)


## Hurts the active character. `from_x` is where the blow came from (the body is pushed
## the other way); `strength` is a Hit value: AUTO decides by the HP lost.
##   LIGHT  a short flinch (hurt_time) with a small push
##   HEAVY  thrown in an arc, lands on the ground, gets up (see _process_hurt)
## Nothing happens during invincibility, a special, HEX BARRIER or a parry. The Defense
## armor never loses control; ECHO's crawler form only ever flinches.
func take_damage(amount: int, from_x: float, strength: int = Hit.AUTO) -> void:
	if god_mode or invuln_timer > 0.0 or barrier_timer > 0.0 or state in [State.DEAD, State.FROZEN, State.SPECIAL]:
		return
	if attack != null and attack.try_parry():
		register_hit()
		return
	var scaled := float(amount)
	if state == State.DASH and not air_dashing:
		scaled *= stats.dash_damage_mult
	if not is_on_floor():
		scaled *= stats.air_damage_mult
	scaled *= damage_taken_mult * stats.damage_taken
	var lost := maxi(1, ceili(scaled))
	var heavy := strength == Hit.HEAVY or (strength == Hit.AUTO and lost >= heavy_damage)
	if mini:
		heavy = false
	last_hit = Hit.HEAVY if heavy else Hit.LIGHT
	hp = maxi(hp - lost, 0)
	# The same short hit-stop for both (it adds real time to the loss of control); a
	# heavy hit shakes the screen as well.
	get_tree().call_group("shaker", "hitstop", 0.07)
	if heavy:
		get_tree().call_group("shaker", "shake", 2.5, 0.2)
	hp_changed.emit(hp, max_hp)
	Autoloads.sfx("hurt")
	if hp == 0:
		_character_down()
		return
	hit_flash = HIT_FLASH
	hit_blink = true
	flinch_face = 0
	flying = false
	hovering = false
	gliding = false
	var away := signf(global_position.x - from_x)
	if away == 0.0:
		away = -facing
	if not stats.knockback:
		# Defense armor (super armor): control is never lost. A light hit only starts
		# the invincibility; a heavy one also slides the braced armor back a little.
		invuln_timer = heavy_invuln_time if heavy else invuln_time - hurt_time
		if heavy:
			_brace = away * brace_push
		return
	state = State.HURT
	air_dashing = false
	dash_momentum = false
	wall_lock_timer = 0.0
	shoot_pose_timer = 0.0
	_set_crouch(false)
	if attack != null:
		attack.deactivate()
	if heavy:
		hurt_phase = Hurt.KNOCKBACK
		hurt_timer = 0.0
		hurt_clock = 0.0
		hurt_scale = 1.0
		hurt_tight = false
		invuln_timer = heavy_invuln_time
		# Thrown back first: the body turns to face what hit it.
		facing = -int(away)
		charging = false
		charge_time = 0.0
		Autoloads.stop_sfx("charge")
		var speed := knock_speed + knock_per_damage * minf(lost, KNOCK_DAMAGE_CAP)
		velocity = Vector2(away * speed, -knock_up)
	else:
		hurt_phase = Hurt.FLINCH
		hurt_timer = hurt_time
		invuln_timer = invuln_time
		# The flinching figure turns to what hit it (a recoil away from a blow in the
		# back would read as a hit from the front); `facing` itself is left alone.
		flinch_face = -int(away)
		velocity = Vector2(away * flinch_push, maxf(velocity.y, 0.0))


## Strength a damage source asks for (a Hit value). In order: a "heavy" meta on the
## node (true = HEAVY, false = LIGHT), its hit_strength() (enemy bodies, enemy shots,
## damage zones), a plain `heavy` property set to true, else AUTO.
static func hit_strength_of(src) -> int:
	if src == null or not (src is Object):
		return Hit.AUTO
	if src.has_meta("heavy"):
		return Hit.HEAVY if src.get_meta("heavy") else Hit.LIGHT
	if src.has_method("hit_strength"):
		return clampi(int(src.hit_strength()), Hit.AUTO, Hit.HEAVY)
	if src.get("heavy") == true:
		return Hit.HEAVY
	return Hit.AUTO


func heal(amount: int) -> void:
	hp = mini(hp + amount, max_hp)
	hp_changed.emit(hp, max_hp)


func heal_full() -> void:
	for c in party:
		c.max_hp = max_hp
		if c.hp > 0:
			c.hp = max_hp
	hp = max_hp
	hp_changed.emit(hp, max_hp)


func refill_weapons() -> void:
	for id in WeaponShot.ORDER:
		weapon_energy[id] = WeaponShot.MAX_ENERGY


## Weapon capsule: refills the selected weapon, or the emptiest one on the buster.
func add_weapon_energy(amount: float) -> void:
	var target: String = weapons[weapon_index]
	if target == "buster":
		var lowest := WeaponShot.MAX_ENERGY
		for id in weapons:
			if id != "buster" and weapon_energy[id] < lowest:
				lowest = weapon_energy[id]
				target = id
	if target != "buster":
		weapon_energy[target] = minf(weapon_energy[target] + amount, WeaponShot.MAX_ENERGY)


func current_weapon() -> String:
	return weapons[weapon_index]


func die() -> void:
	if god_mode or state == State.DEAD:
		return
	state = State.DEAD
	Autoloads.sfx("death")
	get_tree().call_group("shaker", "shake", 3.0, 0.35)
	hp = 0
	for c in party:
		c.hp = 0
	hp_changed.emit(hp, max_hp)
	velocity = Vector2.ZERO
	charging = false
	flying = false
	for id in _visuals:
		_visuals[id].visible = false
	var fx := Explosion.new()
	fx.big = true
	fx.position = position + Vector2(0, -BODY_SIZE.y / 2.0)
	get_parent().add_child(fx)
	died.emit()


## Stops all control (stage clear).
func freeze() -> void:
	state = State.FROZEN
	hurt_phase = Hurt.NONE
	# Nothing can hurt a frozen player: no invincibility left to show on the clear pose.
	invuln_timer = 0.0
	hit_blink = false
	velocity = Vector2.ZERO
	charging = false
	flying = false
	hovering = false


func _set_crouch(on: bool) -> void:
	if on == crouching:
		return
	crouching = on
	if mini:
		return
	var size := Vector2(BODY_SIZE.x - 4, 14.0) if on else BODY_SIZE - Vector2(4, 6)
	_hurt_shape.shape.size = size
	_hurt_shape.position = Vector2(0, -size.y / 2.0 - 1.0)


## ECHO's small form: smaller body for 1-tile gaps. Returns false when there is
## no room to stand back up.
func set_mini(on: bool) -> bool:
	if on == mini:
		return true
	if not on and not _has_headroom():
		return false
	mini = on
	var size := MINI_SIZE if on else BODY_SIZE
	_body_shape.shape.size = size
	_body_shape.position = Vector2(0, -size.y / 2.0)
	_hurt_shape.shape.size = size - Vector2(2, 2) if on else BODY_SIZE - Vector2(4, 6)
	_hurt_shape.position = Vector2(0, -size.y / 2.0)
	_recompute_stats()
	return true


func is_alive() -> bool:
	return state != State.DEAD


func is_dashing() -> bool:
	return state == State.DASH


func is_wall_sliding() -> bool:
	return state == State.WALL_SLIDE


func is_hurt() -> bool:
	return state == State.HURT


## Thrown through the air by a heavy hit.
func is_knocked_back() -> bool:
	return state == State.HURT and hurt_phase == Hurt.KNOCKBACK


## On the ground after a heavy hit (lying or getting up).
func is_down() -> bool:
	return state == State.HURT and hurt_phase in [Hurt.DOWN, Hurt.GETUP]


## Animation of the current hit reaction (sprite_visual.gd plays it while is_hurt()):
## "hurt" (flinch), "knockback" (tumble), "down" (flat on the ground), "getup". Without
## room for that (hurt_tight): a body that flew into a wall drops down it upright
## ("hurt"), and one that lands at a wall or at the edge of the floor slumps sitting
## ("down_wall") instead of lying across them.
func hurt_anim() -> String:
	match hurt_phase:
		Hurt.KNOCKBACK:
			return "hurt" if hurt_tight else "knockback"
		Hurt.DOWN:
			return "down_wall" if hurt_tight else "down"
		Hurt.GETUP:
			return "getup"
	return "hurt"


func state_name() -> String:
	return State.keys()[state]


## 0 = not charged, 1 = mid charge, 2 = full charge.
func charge_level() -> int:
	if not charging:
		return 0
	if charge_time >= charge_lv2_time:
		return 2
	if charge_time >= charge_lv1_time:
		return 1
	return 0


## Direction the body (and weapon) points: away from the wall while sliding, towards
## the blow during a flinch.
func visual_facing() -> int:
	if state == State.WALL_SLIDE:
		return -wall_dir
	if state == State.HURT and hurt_phase == Hurt.FLINCH and flinch_face != 0:
		return flinch_face
	return facing


func special_ready() -> bool:
	return character == "ix" and stats.special != "" and core >= CORE_MAX


## One-line HUD status for the active character.
func status_text() -> String:
	if attack != null:
		return attack.status_text()
	var w := current_weapon()
	if w == "buster":
		return "BUSTER"
	return "%s  %d" % [WeaponShot.INFO[w].name, int(weapon_energy[w])]


## Weapon energy 0..1 for the HUD bar, or -1 when not applicable.
func status_fraction() -> float:
	if character != "ix" or current_weapon() == "buster":
		return -1.0
	return weapon_energy[current_weapon()] / WeaponShot.MAX_ENERGY


# --- per-frame steps -----------------------------------------------------------------

func _read_input(delta: float) -> void:
	if not scripted:
		var axis := Input.get_axis("move_left", "move_right")
		in_dir = 0 if absf(axis) < 0.5 else int(signf(axis))
		in_up = Input.is_action_pressed("move_up")
		in_down = Input.is_action_pressed("move_down")
		in_jump = Input.is_action_pressed("jump")
		in_shoot = Input.is_action_pressed("shoot")
		in_dash = Input.is_action_pressed("dash")
		in_special = Input.is_action_pressed("special")
		in_tag = Input.is_action_pressed("tag")
		in_wprev = Input.is_action_pressed("weapon_prev")
		in_wnext = Input.is_action_pressed("weapon_next")
	if control_lock > 0.0:
		control_lock -= delta
		in_dir = 0
		in_up = false
		in_down = false
		in_jump = false
		in_shoot = false
		in_dash = false
		in_special = false
		in_tag = false
	jump_pressed = _edge("jump", in_jump)
	shoot_pressed = _edge("shoot", in_shoot)
	dash_pressed = _edge("dash", in_dash)
	special_pressed = _edge("special", in_special)
	tag_pressed = _edge("tag", in_tag)
	wprev_pressed = _edge("wprev", in_wprev)
	wnext_pressed = _edge("wnext", in_wnext)


func _edge(key: String, held: bool) -> bool:
	var pressed: bool = held and not _prev[key]
	_prev[key] = held
	return pressed


func _tick_timers(delta: float) -> void:
	coyote_timer = maxf(coyote_timer - delta, 0.0)
	jump_buffer_timer = maxf(jump_buffer_timer - delta, 0.0)
	wall_lock_timer = maxf(wall_lock_timer - delta, 0.0)
	invuln_timer = maxf(invuln_timer - delta, 0.0)
	if invuln_timer <= 0.0:
		hit_blink = false
	hit_flash = maxf(hit_flash - delta, 0.0)
	barrier_timer = maxf(barrier_timer - delta, 0.0)
	shoot_pose_timer = maxf(shoot_pose_timer - delta, 0.0)
	if jump_pressed:
		jump_buffer_timer = jump_buffer_time


func _process_move(delta: float) -> void:
	var on_floor := is_on_floor()
	var locked: bool = attack != null and attack.locks_movement()
	if on_floor:
		coyote_timer = coyote_time
		dash_momentum = false
		air_dashes_left = stats.air_dashes
		_dual_granted = false
		flying = false
		hover_left = _hover_time()
	wall_dir = _probe_wall()
	_zone = env.zone_at(global_position + Vector2(0, -BODY_SIZE.y / 2.0)) if env != null else ""
	_on_ice = on_floor and env != null and env.is_ice_at(global_position + Vector2(0, 2))
	var grav_mult := 1.0
	var fall_cap := max_fall_speed
	if _zone == "water":
		grav_mult = 0.45
		fall_cap = 120.0
	elif _zone == "lowg":
		grav_mult = 0.3
		fall_cap = 110.0

	# Dash. Ground dash ends on timer, release, turning around, or running off a
	# ledge (which keeps the speed as air momentum). Air dash needs Aero LEG or
	# the hybrid bonus and holds altitude.
	if state == State.DASH:
		dash_timer -= delta
		if air_dashing:
			if dash_timer <= 0.0 or on_floor or wall_dir == dash_dir:
				_end_air_dash()
		elif not on_floor:
			state = State.NORMAL
			dash_momentum = true
			_grant_dual_core()
		elif dash_pressed and dash_chain_left > 0:
			dash_chain_left -= 1
			dash_timer = dash_time
			_hits.clear()
		elif dash_timer <= 0.0 or (not in_dash and not stats.dash_commit) \
				or (in_dir != 0 and in_dir != dash_dir) or locked:
			state = State.NORMAL
	elif dash_pressed and not locked:
		if on_floor:
			_start_dash(false)
		elif air_dashes_left > 0 and state != State.WALL_SLIDE:
			_start_dash(true)

	# Crouch: Down on the ground. A crouch slash keeps the swordsman down until it ends.
	var hold_low: bool = attack != null and attack.holds_crouch()
	_set_crouch((in_down or hold_low) and on_floor and state == State.NORMAL and not mini and not flying
			and not hovering)

	if state == State.DASH:
		facing = dash_dir
	elif in_dir != 0 and wall_lock_timer <= 0.0 and not locked:
		facing = in_dir

	# Jump > wall kick > flight (Aero LEG) > hover (ECHO), all from a buffered press.
	if jump_buffer_timer > 0.0 and not locked:
		if on_floor and in_down and _drop_through():
			pass
		elif on_floor or coyote_timer > 0.0:
			_jump()
		elif wall_dir != 0:
			_wall_kick()
		elif jump_pressed and stats.flight and core >= 10.0 and not flying:
			flying = true
			jump_buffer_timer = 0.0
			if air_dashing:
				_end_air_dash()
		elif jump_pressed and hover_left > 0.0 and not hovering:
			hovering = true
			jump_buffer_timer = 0.0
	if flying and (not in_jump or core <= 0.0 or on_floor):
		flying = false
	if hovering and (not in_jump or hover_left <= 0.0 or on_floor):
		hovering = false

	# Horizontal: no air inertia, like classic action platformers.
	if state == State.DASH:
		velocity.x = dash_dir * dash_speed
	elif locked and on_floor:
		# Sword combos step forward a little on each slash (saber_attack.gd lunge()).
		velocity.x = attack.lunge() * visual_facing() if attack.has_method("lunge") else 0.0
	elif crouching:
		velocity.x = 0.0
	elif wall_lock_timer <= 0.0:
		var target := in_dir * (dash_speed if dash_momentum else walk_speed)
		velocity.x = move_toward(velocity.x, target, 260.0 * delta) if _on_ice else target

	# Vertical.
	if air_dashing:
		velocity.y = 0.0
	elif flying:
		velocity.y = -flight_speed
		set_core(core - flight_cost * delta)
	elif hovering:
		velocity.y = 0.0
		hover_left -= delta
	else:
		if not in_jump and velocity.y < -jump_cut_velocity:
			velocity.y = -jump_cut_velocity
		if not on_floor:
			velocity.y = minf(velocity.y + gravity * grav_mult * delta, fall_cap)
	if _zone == "lift" and not air_dashing:
		velocity.y = move_toward(velocity.y, -160.0, 2200.0 * delta)

	var sliding := not on_floor and velocity.y > 0.0 and wall_dir != 0 \
			and in_dir == wall_dir and wall_lock_timer <= 0.0 and state != State.DASH and not mini
	if sliding:
		velocity.y = minf(velocity.y, wall_slide_speed)
		dash_momentum = false
		air_dashes_left = stats.air_dashes
		hover_left = _hover_time()
		state = State.WALL_SLIDE
		gliding = false
	else:
		if state == State.WALL_SLIDE:
			state = State.NORMAL
		gliding = stats.glide and not on_floor and in_jump and velocity.y > 0.0 \
				and not flying and state == State.NORMAL
		if gliding:
			velocity.y = minf(velocity.y, glide_fall_speed)


## State.HURT, one phase per frame:
##   FLINCH     light hit: no control for hurt_time while the push brakes to a stop.
##   KNOCKBACK  heavy hit: flies on the launch velocity under gravity until it lands
##              (-> DOWN). Walls stop the flight and the body drops down them; one
##              that comes down with only its edge on a ledge slips off it; after
##              knock_air_time in the air control comes back there.
##   DOWN       lies where it landed for down_time (skidding to a stop, never off the
##              edge of its floor), then GETUP.
##   GETUP      gets up for getup_time; a fresh jump or dash press ends it at once.
## After a fall longer than the flat-ground arc DOWN and GETUP are shortened so the
## whole reaction stays within knock_max_time (_knock_land()).
## Invincibility is held at heavy_invuln_time through all heavy phases, so the full
## time is still left when control returns.
func _process_hurt(delta: float) -> void:
	var on_floor := is_on_floor()
	_zone = env.zone_at(global_position + Vector2(0, -BODY_SIZE.y / 2.0)) if env != null else ""
	if not on_floor:
		var grav := gravity * (0.45 if _zone == "water" else (0.3 if _zone == "lowg" else 1.0))
		velocity.y = minf(velocity.y + grav * delta, max_fall_speed)
	if hurt_phase != Hurt.FLINCH:
		invuln_timer = maxf(invuln_timer, heavy_invuln_time)
		hurt_clock += delta
	match hurt_phase:
		Hurt.KNOCKBACK:
			hurt_timer += delta
			if is_on_wall() and get_wall_normal().x * facing > 0.0:
				# Flew back first into a wall: upright against it for the rest of the fall.
				hurt_tight = true
			if on_floor and velocity.y >= 0.0 and _floor_at(0.0):
				_knock_land()
			else:
				if on_floor and velocity.y >= 0.0 and absf(velocity.x) < KNOCK_SLIP:
					# Came down with only the edge of the body on a ledge: it does not lie
					# there half over the drop, it slips off on its way.
					velocity.x = -facing * KNOCK_SLIP
				if hurt_timer >= knock_air_time:
					_end_hurt()
		Hurt.DOWN, Hurt.GETUP:
			velocity.x = move_toward(velocity.x, 0.0, KNOCK_BRAKE * delta)
			_skid_stop(delta)
			hurt_timer -= delta
			if not on_floor:
				# The floor is gone (it crumbled or moved away): tumbling again, but
				# not for long.
				hurt_phase = Hurt.KNOCKBACK
				hurt_timer = knock_air_time * 0.5
			elif hurt_phase == Hurt.DOWN:
				if hurt_timer <= 0.0:
					hurt_phase = Hurt.GETUP
					hurt_timer = getup_time * hurt_scale
			elif hurt_timer <= 0.0:
				_end_hurt()
			elif jump_buffer_timer > 0.0 or dash_pressed:
				# Quick rise: the press that ended the get-up acts in this same frame.
				_end_hurt()
				_process_move(delta)
		_:
			hurt_timer -= delta
			velocity.x = move_toward(velocity.x, 0.0, flinch_push / maxf(hurt_time, 0.01) * delta)
			# Keep the charge while held; releasing during the flinch drops it.
			if charging:
				if in_shoot:
					charge_time += delta
				else:
					charging = false
					charge_time = 0.0
			if hurt_timer <= 0.0:
				_end_hurt()


## A thrown body lands: KNOCKBACK -> DOWN. Decides once how it comes to rest (lying
## flat, or slumped where there is no room for that) and how long it stays down: all
## of down_time + getup_time, or less when the fall was long (knock_max_time).
func _knock_land() -> void:
	hurt_phase = Hurt.DOWN
	var full := maxf(down_time + getup_time, 0.01)
	hurt_scale = minf(maxf(knock_max_time - hurt_clock, KNOCK_MIN_GROUND), full) / full
	hurt_timer = down_time * hurt_scale
	hurt_tight = not _room_to_lie()
	_skid_stop(get_physics_process_delta_time())
	Autoloads.sfx("land")
	_land_dust()


## A body skidding on the ground stops at the edge of the floor: no step this frame
## that would leave the middle of the feet over a drop.
func _skid_stop(delta: float) -> void:
	if velocity.x != 0.0 and not _floor_at(velocity.x * delta + signf(velocity.x)):
		velocity.x = 0.0


## Room to lie flat where a landing body skids to rest: no wall within LIE_ROOM behind
## that spot, and floor under where the head would lie.
func _room_to_lie() -> bool:
	var back := -float(facing)
	var reach := LIE_ROOM + velocity.x * velocity.x / (2.0 * KNOCK_BRAKE)
	if test_move(global_transform, Vector2(back * reach, 0.0)):
		return false
	return _floor_at(back * (BODY_SIZE.x / 2.0 + reach))


## True when there is ground right under the point `dx` px to the side of the feet.
func _floor_at(dx: float) -> bool:
	var query := PhysicsPointQueryParameters2D.new()
	query.position = global_position + Vector2(dx, 2.0)
	query.collision_mask = Layers.WORLD
	return not get_world_2d().direct_space_state.intersect_point(query, 1).is_empty()


## Dust kicked up where a thrown body hits the ground.
func _land_dust() -> void:
	if get_parent() == null:
		return
	var fx := SpriteFx.new()
	fx.setup("land_dust")
	fx.position = position + Vector2(0, -5.0)
	get_parent().add_child(fx)


## Control returns.
func _end_hurt() -> void:
	state = State.NORMAL
	hurt_phase = Hurt.NONE
	hurt_timer = 0.0
	flinch_face = 0


## A thrown body never leaves the stage sideways. Walls and closed boss doors stop it
## like any other move (it never moves faster than a dash); this covers a stage edge
## that has no wall.
func _keep_in_level() -> void:
	if env == null or not env.has_method("pixel_size"):
		return
	var half := BODY_SIZE.x / 2.0
	var x := clampf(global_position.x, half, maxf(env.pixel_size().x - half, half))
	if x != global_position.x:
		global_position.x = x
		velocity.x = 0.0


func _process_attack(delta: float) -> void:
	if attack != null and character != "ix":
		if wprev_pressed:
			attack.cycle(-1)
		elif wnext_pressed:
			attack.cycle(1)
		attack.update(delta)
		return
	if (wprev_pressed or wnext_pressed) and weapons.size() > 1:
		weapon_index = (weapon_index + (1 if wnext_pressed else -1) + weapons.size()) % weapons.size()
		Autoloads.sfx("weapon_switch")
		charging = false
		charge_time = 0.0
		# The Brave blade only runs on the buster slot: a swing in progress ends with
		# the switch instead of holding the player (locked, or down in a crouch slash).
		if attack != null:
			attack.deactivate()
	if special_pressed and special_ready():
		_start_special(stats.special)
		return
	var w := current_weapon()
	if w != "buster":
		if shoot_pressed:
			_fire_weapon(w)
		return
	if stats.weapon == "rapid":
		_process_rapid(delta)
		return
	var blade: bool = stats.weapon == "saber" and attack != null
	if blade:
		# Brave armor: tap = beam saber combo, hold = charge a crescent slash.
		attack.update(delta)
	if shoot_pressed:
		if not blade:
			_fire(0)
		charging = true
		charge_time = 0.0
	elif charging and in_shoot:
		var before := charge_time
		charge_time += delta
		if before < charge_lv1_time and charge_time >= charge_lv1_time:
			Autoloads.sfx("charge")
		elif before < charge_lv2_time and charge_time >= charge_lv2_time:
			Autoloads.sfx("charge_full")
	elif charging:
		charging = false
		Autoloads.stop_sfx("charge")
		if charge_time >= charge_lv2_time:
			_fire(2)
		elif charge_time >= charge_lv1_time:
			_fire(1)
		charge_time = 0.0


## Boost armor: holding the button streams small green rounds (no charge).
func _process_rapid(delta: float) -> void:
	charging = false
	if in_shoot:
		_rapid_t -= delta
		if _rapid_t <= 0.0:
			_fire(0)
			_rapid_t = 0.09
	else:
		_rapid_t = 0.0


func _regen_core(delta: float) -> void:
	if flying or state == State.SPECIAL:
		return
	var rate: float = stats.core_regen_ground if is_on_floor() else stats.core_regen_air
	if rate > 0.0:
		set_core(core + rate * delta)


func _check_damage() -> void:
	if _touch_lethal():
		return
	if state == State.SPECIAL:
		return
	# Vanguard LEG: the dash itself is an attack.
	if state == State.DASH and stats.dash_attack > 0:
		for body in hurtbox.get_overlapping_bodies():
			if body.is_in_group("enemy") and not _hits.has(body):
				_hits[body] = true
				body.take_damage(stats.dash_attack, "dash")
				register_hit()
	if barrier_timer > 0.0:
		# HEX BARRIER: enemy shots touching the dome burst on it.
		for area in hurtbox.get_overlapping_areas():
			if area.is_in_group("enemy_shot"):
				area.hit()
	# Invincible: enemy shots and bodies pass through.
	if invuln_timer > 0.0:
		return
	for area in hurtbox.get_overlapping_areas():
		if area.is_in_group("damaging"):
			take_damage(area.damage, _zone_from_x(area), hit_strength_of(area))
			return
		if area.is_in_group("enemy_shot"):
			if shield_blocks(area.global_position.x):
				area.hit()
				_shield_spark(area.global_position)
				continue
			take_damage(area.damage, _shot_from_x(area), hit_strength_of(area))
			area.hit()
			return
	for body in hurtbox.get_overlapping_bodies():
		if body.is_in_group("enemy") and not body.is_queued_for_deletion() \
				and body.get_contact_damage() > 0:
			take_damage(body.get_contact_damage(), body.global_position.x, hit_strength_of(body))
			return


## Where a damage zone's blow comes from, so the body is pushed away from the zone: the
## nearest point on the middle line of its closest collision rectangle (the axis of a
## pillar, column or slanted beam; the centre of other shapes). Straight over or under
## that line the zone has no side (floor lanes, beams along the ground): then its
## emitter decides, if it names one (`from_x`, the mouth of a boss's beam), and else
## the body's own motion (pushed back the way it came; standing still, backwards).
func _zone_from_x(zone: Node2D) -> float:
	var centre: Vector2 = _body_shape.global_position
	var best := INF
	var from_x := centre.x
	for cs in zone.get_children():
		if not (cs is CollisionShape2D) or cs.disabled or cs.shape == null:
			continue
		var xf: Transform2D = cs.global_transform
		var spine := Vector2.ZERO
		if cs.shape is RectangleShape2D:
			var half: Vector2 = cs.shape.size / 2.0
			spine = Vector2(maxf(half.x - half.y, 0.0), maxf(half.y - half.x, 0.0))
		var local: Vector2 = xf.affine_inverse() * centre
		var at: Vector2 = xf * Vector2(clampf(local.x, -spine.x, spine.x), clampf(local.y, -spine.y, spine.y))
		var d := at.distance_squared_to(centre)
		if d < best:
			best = d
			from_x = at.x
	if absf(from_x - centre.x) >= ZONE_SIDE:
		return from_x
	var emitter = zone.get("from_x")
	if typeof(emitter) == TYPE_FLOAT and not is_nan(emitter) and absf(emitter - centre.x) >= ZONE_SIDE:
		return emitter
	return global_position.x + signf(velocity.x) * 8.0


## Where an enemy shot's blow comes from: behind the shot along its flight, so a shot
## pushes the way it travels (one dropping straight down pushes away from its centre).
func _shot_from_x(shot: Node2D) -> float:
	var v = shot.get("velocity")
	if typeof(v) == TYPE_VECTOR2 and absf(v.x) > 20.0:
		return global_position.x - signf(v.x) * 8.0
	return shot.global_position.x


## Defense armor: the front shield stops an enemy shot coming from the side IX faces,
## unless IX is shooting, charging, dashing or hurt.
func shield_blocks(from_x: float) -> bool:
	if character != "ix" or not stats.shield or charging or shoot_pose_timer > 0.0:
		return false
	if state != State.NORMAL:
		return false
	return signf(from_x - global_position.x) == float(visual_facing())


func _shield_spark(at: Vector2) -> void:
	Autoloads.sfx("parry")
	var fx := Explosion.new()
	fx.size = 6.0
	fx.duration = 0.18
	fx.tint = ArmorFx.energy("defense")[2]
	get_parent().add_child(fx)
	fx.global_position = at


# --- specials (armor sets, tag combo) --------------------------------------------------------

func _start_special(kind: String) -> void:
	Autoloads.sfx("special")
	get_tree().call_group("shaker", "shake", 2.0, 0.25)
	if kind == "barrier":
		# Defense armor: HEX BARRIER, keep moving inside a dome that stops everything.
		set_core(0.0)
		barrier_timer = 2.5
		notice.emit("HEX BARRIER")
		return
	if kind == "snipe":
		# Ranger armor: LOCK-ON SNIPE, one huge piercing beam across the screen.
		set_core(0.0)
		var shot := PlayerShot.new()
		shot.setup(2, visual_facing())
		shot.family = "ranger"
		shot.make_rifle(3)
		shot.source = self
		shot.reach = shot_reach()
		shot.position = shot_origin(visual_facing(), 3.0)
		get_parent().add_child(shot)
		shoot_pose_timer = 0.4
		notice.emit("LOCK-ON SNIPE")
		return
	state = State.SPECIAL
	special_kind = kind
	special_phase = 0
	var box: Array = SPECIAL_BOX.get(kind, [BODY_SIZE, Vector2(0, -BODY_SIZE.y / 2.0)])
	_hits.clear()
	charging = false
	charge_time = 0.0
	flying = false
	gliding = false
	hovering = false
	air_dashing = false
	match kind:
		"overdrive", "drive", "tag_strike", "nova":
			if kind != "tag_strike":
				set_core(0.0)
			special_timer = {"overdrive": overdrive_time, "drive": overdrive_time, "nova": 0.6, "tag_strike": 0.25}[kind]
			dash_dir = in_dir if in_dir != 0 else facing
			facing = dash_dir
		_:
			set_core(0.0)
			special_timer = 0.22
			velocity = Vector2(0.0, -260.0 if is_on_floor() else -60.0)
	(_special_shape.shape as RectangleShape2D).size = box[0]
	_special_shape.position = Vector2(box[1].x * facing, box[1].y)


func _process_special(delta: float) -> void:
	special_timer -= delta
	if special_kind in ["overdrive", "drive", "tag_strike", "nova"]:
		var speed: float = {"overdrive": overdrive_speed, "drive": overdrive_speed * 1.15, "nova": 460.0,
				"tag_strike": 380.0}[special_kind]
		velocity = Vector2(dash_dir * speed, 0.0)
		if special_timer <= 0.0:
			_end_special()
	elif special_phase == 0:  # Sky Breaker: rise / hang
		velocity.x = 0.0
		velocity.y = minf(velocity.y + gravity * delta, 0.0)
		if special_timer <= 0.0:
			special_phase = 1
	elif special_phase == 1:  # dive
		velocity = Vector2(0.0, skybreaker_speed)
	else:  # landing recovery
		velocity = Vector2.ZERO
		if special_timer <= 0.0:
			_end_special()
	var struck: Array = hurtbox.get_overlapping_bodies()
	struck.append_array(special_box.get_overlapping_bodies())
	for body in struck:
		if body.is_in_group("enemy") and not _hits.has(body):
			_hits[body] = true
			body.take_damage(special_damage + (2 if special_kind == "nova" else 0), special_kind)
			_special_spark(body)


func _special_after_move() -> void:
	if special_kind in ["overdrive", "drive", "tag_strike", "nova"] and is_on_wall():
		_end_special()
	elif special_kind in ["skybreaker", "dive"] and special_phase == 1 and is_on_floor():
		special_phase = 2
		special_timer = 0.2
		for d in [-1, 1]:
			var wave := Shockwave.new()
			wave.dir = d
			wave.position = position
			get_parent().add_child(wave)


## Hit spark in the special's armor colour where a rush / dive strikes an enemy.
func _special_spark(body: Node) -> void:
	if not (body is Node2D) or not is_instance_valid(body):
		return
	var fx := Explosion.new()
	fx.size = 7.0
	fx.duration = 0.2
	var fam: String = ArmorFx.SPECIAL_FAMILY.get(special_kind, armor_family("arm"))
	fx.tint = ArmorFx.energy(fam)[1]
	get_parent().add_child(fx)
	fx.global_position = (body.global_position + global_position) * 0.5 + Vector2(0, -12)


func _end_special() -> void:
	state = State.NORMAL
	special_kind = ""
	invuln_timer = maxf(invuln_timer, 0.25)


# --- helpers ------------------------------------------------------------------------

func _character_down() -> void:
	var mate = partner()
	if mate == null or mate.hp <= 0:
		die()
		return
	var down_id := character
	party[active].hp = 0
	_puff(Color("e34f5b"))
	_leave_character()
	state = State.NORMAL
	hurt_phase = Hurt.NONE
	_activate(1 - active)
	invuln_timer = 1.5
	hit_blink = true
	swap_cooldown = SWAP_COOLDOWN
	notice.emit("%s 다운 — %s 교대" % [character_name(down_id), character_name()])


func _hover_time() -> float:
	return maxf(CHARACTERS[character].hover, stats.get("hover", 0.0))


func _recompute_stats() -> void:
	stats = ArmorData.compute(armor if character == "ix" else "neutral")
	var def: Dictionary = CHARACTERS[character]
	walk_speed = stats.walk_speed * def.walk
	dash_speed = stats.dash_speed * def.dash
	dash_time = stats.dash_time
	if mini:
		walk_speed = 110.0
	air_dashes_left = mini(air_dashes_left, stats.air_dashes)


func _start_dash(air: bool) -> void:
	Autoloads.sfx("dash")
	state = State.DASH
	air_dashing = air
	dash_dir = in_dir if in_dir != 0 else facing
	_hits.clear()
	if air:
		dash_timer = air_dash_time
		air_dashes_left -= 1
		velocity.y = 0.0
		dash_momentum = false
		flying = false
		hovering = false
	else:
		dash_timer = dash_time
		dash_chain_left = stats.dash_chain - 1


func _end_air_dash() -> void:
	state = State.NORMAL
	air_dashing = false


## Hybrid 2+2 bonus: one extra air dash after a dash jump / dash run-off.
func _grant_dual_core() -> void:
	if stats.dual_core and not _dual_granted:
		_dual_granted = true
		air_dashes_left += 1


func _jump() -> void:
	Autoloads.sfx("jump")
	var coyote_dash := _coyote_dash()
	velocity.y = -jump_velocity * (0.85 if mini else 1.0) * (1.12 if _zone == "water" else 1.0)
	jump_buffer_timer = 0.0
	coyote_timer = 0.0
	dash_momentum = (state == State.DASH and not air_dashing) or coyote_dash
	if dash_momentum:
		_grant_dual_core()
	if state == State.DASH:
		state = State.NORMAL
	air_dashing = false


func _wall_kick() -> void:
	Autoloads.sfx("wall_kick")
	velocity.y = -jump_velocity
	jump_buffer_timer = 0.0
	dash_momentum = in_dash
	velocity.x = -wall_dir * (dash_speed if dash_momentum else wall_kick_speed)
	wall_lock_timer = wall_kick_lock
	facing = -wall_dir
	state = State.NORMAL
	air_dashing = false
	flying = false
	hovering = false


## Where IX's shots leave (parent space): the drawn muzzle of the frame on screen —
## the buster fist, or Ranger's rifle — so every armor's shots line up with its arm.
## MUZZLE is the fallback without a sprite. `half_h` is half the shot's height.
func shot_origin(dir: int, half_h := 2.0) -> Vector2:
	var m := MUZZLE
	if visual != null and visual.has_method("muzzle_right"):
		m = visual.muzzle_right()
	return clear_point(Vector2(0, -8), Vector2(m.x * dir, m.y), half_h + 1.0)


## How far below the muzzle IX's shots still hit enemies: down to the old shot line
## (MUZZLE), which the game's enemies and bosses were sized for.
func shot_reach() -> float:
	var m := MUZZLE
	if visual != null and visual.has_method("muzzle_right"):
		m = visual.muzzle_right()
	if crouching:
		# Crouched: the shot sweeps the ground in front, down to 2 px over the floor.
		return maxf(-2.0 - m.y, 0.0)
	return maxf(MUZZLE.y - m.y, 0.0)


## A point for a shot to start at: `to` (local), or, when the level is in the way
## between `from` (inside the body) and `to` (a low ceiling over the muzzle, a wall
## right in front of it), the last free point before it, `margin` short of the wall.
func clear_point(from: Vector2, to: Vector2, margin: float) -> Vector2:
	var a := global_position + from
	var b := global_position + to
	var reach := (b - a).normalized() * margin
	if is_inside_tree():
		var query := PhysicsRayQueryParameters2D.create(a, b + reach, Layers.WORLD)
		var hit := get_world_2d().direct_space_state.intersect_ray(query)
		if not hit.is_empty():
			var free: Vector2 = hit.position - reach
			# Never behind the starting point.
			if (free - a).dot(b - a) < 0.0:
				free = a
			return position + (free - global_position)
	return position + to


func _fire(level: int) -> void:
	if level == 0 and get_tree().get_nodes_in_group("player_shot_small").size() >= int(stats.get("max_small_shots", max_small_shots)):
		return
	var dir := visual_facing()
	var origin := shot_origin(dir, PlayerShot.SIZES[level].y * 0.5)
	var angles := [0.0]
	if level > 0 and stats.spread:
		angles = [0.0, -SPREAD_ANGLE, SPREAD_ANGLE]
	for angle in angles:
		var shot := PlayerShot.new()
		shot.setup(level, dir, angle, angles.size() > 1)
		shot.source = self
		shot.breaker = stats.breaker and level > 0
		shot.homing = stats.homing and level == 0
		shot.pierce_all = stats.pierce_all and level == 2
		shot.plasma = stats.plasma and level == 2
		shot.family = armor_family("arm")
		if stats.weapon == "rifle":
			shot.make_rifle(level)
		shot.reach = shot_reach()
		shot.position = origin
		get_parent().add_child(shot)
	Autoloads.sfx(["shoot", "shoot_mid", "shoot_full"][level])
	shoot_pose_timer = 0.3


func _fire_weapon(id: String) -> void:
	var info: Dictionary = WeaponShot.INFO[id]
	if weapon_energy[id] < info.cost:
		return
	if get_tree().get_nodes_in_group("weapon_" + id).size() >= info.max:
		return
	weapon_energy[id] -= info.cost
	Autoloads.sfx("weapon_fire")
	var dir := visual_facing()
	var shot := WeaponShot.new()
	shot.setup(id, dir, self)
	if id == "heat_mirage":
		shot.position = position + Vector2(10 * dir, 0)
	elif id == "pulse_ring":
		shot.position = position + Vector2(0, -14)
	else:
		shot.reach = shot_reach()
		shot.position = shot_origin(dir, 5.0)
	get_parent().add_child(shot)
	shoot_pose_timer = 0.3


func _puff(c: Color) -> void:
	var fx := Explosion.new()
	fx.size = 14.0
	fx.position = position + Vector2(0, -13)
	fx.modulate = c
	get_parent().add_child(fx)


## F1: spikes (every orientation), kill zones and other lethal hazards kill on touch,
## through invincibility and during rush specials alike. True when the player died.
func _touch_lethal() -> bool:
	if god_mode:
		return false
	for area in hurtbox.get_overlapping_areas():
		if area.is_in_group("hazard"):
			die()
			return true
	return false


## E5: Down + jump while standing on a one-way catwalk drops through it (the stage
## decides: level.gd drop_through()). True when it did; the jump is spent.
func _drop_through() -> bool:
	if env == null or not env.has_method("drop_through"):
		return false
	if not env.drop_through(self, (MINI_SIZE.x if mini else BODY_SIZE.x) / 2.0):
		return false
	jump_buffer_timer = 0.0
	coyote_timer = 0.0
	return true


## F8: a jump in the coyote time after dashing off a ledge is a dash jump.
func _coyote_dash() -> bool:
	return dash_momentum and not is_on_floor() and state != State.DASH


## F7: the stage reveal (Ranger) applies only while IX is the active character.
func _refresh_reveal() -> void:
	if env != null and is_instance_valid(env) and env.has_method("refresh_reveal"):
		env.refresh_reveal()


func _has_headroom() -> bool:
	var query := PhysicsShapeQueryParameters2D.new()
	var rect := RectangleShape2D.new()
	rect.size = BODY_SIZE - Vector2(1, 1)
	query.shape = rect
	query.transform = Transform2D(0.0, global_position + Vector2(0, -BODY_SIZE.y / 2.0 - 0.5))
	query.collision_mask = Layers.WORLD
	query.exclude = [get_rid()]
	return get_world_2d().direct_space_state.intersect_shape(query, 1).is_empty()


func _probe_wall() -> int:
	if test_move(global_transform, Vector2(wall_probe, 0)):
		return 1
	if test_move(global_transform, Vector2(-wall_probe, 0)):
		return -1
	return 0


func _rect_shape(size: Vector2, offset: Vector2) -> CollisionShape2D:
	var cs := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = size
	cs.shape = rect
	cs.position = offset
	return cs
