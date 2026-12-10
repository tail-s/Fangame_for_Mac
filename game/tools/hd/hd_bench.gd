extends SceneTree
## HD WORLD draw-cost bench (headless): microseconds of GDScript per redraw of every
## HD element, so a track sees what its painter costs before it reaches a busy screen.
## The cost of a _draw lands where queue_redraw was called (a redraw queued from
## _physics_process runs in the physics step's flush), so it is wall time either way.
##
##   godot --headless --path game -s res://tools/hd/hd_bench.gd
##
## Prints "hdbench <element> <us per redraw>" per element (N instances redrawn per
## frame, 120 frames, median, minus an empty frame) with the one-off cost of baking its
## cached meshes (HdDraw.cached), and a total line. Budget (HD_WORLD.md §7):
## a shot, spark or drop <= 40 us, an enemy <= 80 us, a full HUD redraw <= 400 us.

const PlayerShot = preload("res://scripts/combat/player_shot.gd")
const EnemyShot = preload("res://scripts/combat/enemy_shot.gd")
const Explosion = preload("res://scripts/fx/explosion.gd")
const HitSpark = preload("res://scripts/fx/hit_spark.gd")
const Drop = preload("res://scripts/level/drop.gd")
const Walker = preload("res://scripts/enemies/walker.gd")
const Turret = preload("res://scripts/enemies/turret.gd")
const HdFx = preload("res://scripts/fx/hd_fx.gd")

const N := 20
const FRAMES := 120


func _initialize() -> void:
	_run.call_deferred()


const HdDraw = preload("res://scripts/hd/hd_draw.gd")
var _bake0 := 0
var _t0 := 0
var _t1 := 0


## Two probe nodes queued around the elements: redraws run in queue order in one flush,
## so the probes' draw callbacks bracket exactly the elements' _draw cost.
func _frame_cost(nodes: Array, redraw: Callable, pa: Node2D, pb: Node2D) -> float:
	var samples := PackedFloat32Array()
	for f in FRAMES:
		pa.queue_redraw()
		for n in nodes:
			redraw.call(n, f)
		pb.queue_redraw()
		await process_frame
		await process_frame
		samples.append(_t1 - _t0)
	samples.sort()
	# Median: other processes on the machine only ever add time.
	return samples[FRAMES / 2]


func _bench(label: String, make: Callable, redraw := Callable()) -> float:
	var host := Node2D.new()
	root.add_child(host)
	var nodes := []
	for i in N:
		var n: Node = make.call()
		host.add_child(n)
		n.set_physics_process(false)
		n.set_process(false)
		nodes.append(n)
	var pa := Node2D.new()
	pa.draw.connect(func() -> void: _t0 = Time.get_ticks_usec())
	var pb := Node2D.new()
	pb.draw.connect(func() -> void: _t1 = Time.get_ticks_usec())
	host.add_child(pa)
	host.add_child(pb)
	await process_frame
	var rd := redraw if redraw.is_valid() else _redraw_plain
	var empty := await _frame_cost([], rd, pa, pb)
	var full := await _frame_cost(nodes, rd, pa, pb)
	host.queue_free()
	await process_frame
	var us := maxf(full - empty, 0.0) / N
	var cold := HdDraw.bake_usec - _bake0
	_bake0 = HdDraw.bake_usec
	print("hdbench %-22s %7.1f us   (mesh bakes, once per frame key: %.1f ms)" % [label, us, cold / 1000.0])
	return us


func _redraw_plain(n: Node, f: int) -> void:
	if "_t" in n:
		n._t = fmod(f * 0.013, 0.3)
	# Actor art (HdDraw.actor_art) paints in its own node: redraw that one directly.
	var art = n.get("_art")
	if art != null and is_instance_valid(art):
		art.queue_redraw()
	else:
		n.queue_redraw()


func _shot(lv: int) -> Node:
	var s := PlayerShot.new()
	s.setup(lv, 1)
	s.life = 99.0
	return s


func _spark() -> Node:
	var s := HitSpark.new()
	s.duration = 99.0
	return s


func _explosion(sz: float) -> Node:
	var e := Explosion.new()
	e.size = sz
	e.duration = 99.0
	return e


func _drop(kind: String) -> Node:
	var d := Drop.new()
	d.kind = kind
	d.life = 99.0
	return d


func _fx(strip: String) -> Node:
	var a := HdFx.new()
	a.strip = strip
	return a


func _hud() -> Node:
	var h: Node = load("res://scripts/ui/hud.gd").new()
	h.max_hp = 32
	h.hp = 20
	h.boss_hp = 20
	h.boss_max = 32
	h.boss_name = "TEST"
	h.core = 50.0
	return h


func _redraw_hud(n: Node, f: int) -> void:
	n.core = float(f % 100)
	n._gauges.queue_redraw()


func _run() -> void:
	var total := 0.0
	for lv in 3:
		total += await _bench("player_shot_%d" % lv, _shot.bind(lv))
	total += await _bench("enemy_shot", EnemyShot.new)
	total += await _bench("hit_spark", _spark)
	for sz in [9.0, 22.0]:
		total += await _bench("explosion_%d" % int(sz), _explosion.bind(sz))
	for kind in ["hp", "energy"]:
		total += await _bench("drop_" + kind, _drop.bind(kind))
	total += await _bench("walker", Walker.new)
	total += await _bench("turret", Turret.new)
	total += await _bench("charge_aura", _fx.bind("charge"), func(n, f): n.set_time(f / 60.0))
	total += await _bench("muzzle", _fx.bind("muzzle"), func(n, f): n.set_progress(fmod(f / 10.0, 1.0)))
	total += await _bench("hud_full_redraw", _hud, _redraw_hud)
	print("hdbench total (one of each) %.1f us" % total)
	quit()
