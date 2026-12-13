extends RefCounted
## Capture set "showcase" (T1a, foundation): tools/hd/showcase.txt with the training
## theme: screen A (room) and screen B (outside), each with a frozen tableau of the
## exemplar effects (tap / mid / full buster shots, muzzle flash, charge aura, hit spark,
## small explosion, HP / energy drops, walker, turret), and the HUD with a special
## weapon selected.       showcase_a.png, showcase_a_fire.png, showcase_b.png, showcase_hud_weapon.png

const PlayerShot = preload("res://scripts/combat/player_shot.gd")
const Explosion = preload("res://scripts/fx/explosion.gd")
const HitSpark = preload("res://scripts/fx/hit_spark.gd")
const Drop = preload("res://scripts/level/drop.gd")

const IN_ALL := true
const ORDER := 20


func run(hs: Node) -> void:
	await hs.start_showcase()
	var lv = hs.main.level
	# Screen A: IX holding a full charge (aura) by the catwalk, effects frozen around.
	await hs.place(Vector2(5 * 16 + 8, 12 * 16))
	var p = hs.p()
	p.in_shoot = true
	await hs.frames(150)
	tableau(lv, Vector2(5 * 16, 12 * 16))
	await hs.frames(1)
	await hs.grab("showcase_a")
	# Release: the full charge fires with its muzzle flash.
	p.in_shoot = false
	await hs.frames(2)
	await hs.grab("showcase_a_fire")
	await hs.frames(30)
	# Screen B: outside, by the kill-zone pit.
	await hs.place(Vector2(26 * 16 + 10, 12 * 16))
	p.in_shoot = true
	await hs.frames(70)
	tableau(lv, Vector2(29 * 16, 12 * 16))
	await hs.frames(1)
	await hs.grab("showcase_b")
	hs.release()
	# A special weapon selected: the weapon bar and its emblem show in the HUD.
	if p.weapons.size() > 1:
		p.weapon_index = 1
		await hs.frames(4)
		await hs.grab("showcase_hud_weapon")
		p.weapon_index = 0


## Frozen effects to the right of `feet` (world): three buster levels in flight, a hit
## spark, a small and a mid explosion, both drops.
static func tableau(lv: Node, feet: Vector2) -> void:
	for i in 3:
		var s := PlayerShot.new()
		s.setup(i, 1)
		s.position = feet + Vector2(40 + i * 34, -22 - i * 4)
		s.velocity = Vector2.ZERO
		s.life = 99.0
		lv.add_child(s)
		s.set_physics_process(false)
	var spark := HitSpark.new()
	spark.position = feet + Vector2(150, -30)
	spark.normal = Vector2.LEFT
	spark.duration = 99.0
	spark._t = 0.05
	lv.add_child(spark)
	for spec in [[Vector2(178, -40), 5.0, 0.3], [Vector2(214, -34), 14.0, 0.25]]:
		var fx := Explosion.new()
		fx.position = feet + spec[0]
		fx.size = spec[1]
		fx.duration = 99.0
		fx._t = 99.0 * spec[2]
		lv.add_child(fx)
	for spec in [["hp", Vector2(92, -2)], ["energy", Vector2(106, -2)]]:
		var d := Drop.new()
		d.kind = spec[0]
		d.position = feet + spec[1]
		d.life = 99.0
		d._landed = true
		if lv.get("actors") != null:
			lv.actors.add_child(d)
		else:
			lv.add_child(d)
