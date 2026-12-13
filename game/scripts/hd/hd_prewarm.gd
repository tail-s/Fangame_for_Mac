extends Node
## Bakes the cached HD meshes (HdDraw.cached) a stage will need before they are needed,
## a few milliseconds per frame, so no 1-3 ms bake (much more on a loaded machine) lands
## in the middle of a fight. level.gd calls HdPrewarm.attach(self) once at the end of
## _build; the node bakes the queue and frees itself when it is empty.
##
## A track that adds an HD painter drawn every frame gives its script a
##   static func prewarm_entries() -> Array   # [[key, painter], ...], the keys it draws
## and lists the script in SOURCES (player effects and shared pickups, every stage) or in
## ENEMY_SOURCES (only stages whose map spawns that enemy kind, by script). Keys must be
## exactly the keys the painter draws with, or the bake is wasted.
##
## Ownership: T1 owns this file; each track adds its own lines to the two tables only.

const HdDraw = preload("res://scripts/hd/hd_draw.gd")
const HdTex = preload("res://scripts/hd/hd_tex.gd")

## Milliseconds of baking per frame (the frame budget at 60 fps is 16.7 ms; a busy HD
## frame costs about 5-6 ms of CPU on the target).
const BUDGET_USEC := 3000

## Painters every stage uses: the buster, muzzle flashes, both charge auras, the
## explosion and spark of every enemy kill, enemy pellets, the drops.
const SOURCES := [
	"res://scripts/combat/player_shot.gd",
	"res://scripts/fx/hd_fx.gd",
	"res://scripts/fx/explosion.gd",
	"res://scripts/fx/hit_spark.gd",
	"res://scripts/combat/enemy_shot.gd",
	"res://scripts/level/drop.gd",
]
## Enemy painters, baked only when the stage's level spawns that script.
const ENEMY_SOURCES := [
	"res://scripts/enemies/walker.gd",
	"res://scripts/enemies/turret.gd",
]

## Meshes queued by the last attach (tests and hd_bench read it).
static var queued := 0


## Queues the stage's painters and adds the baking node under `level`. Also lets the
## texture cache drop atlases of earlier stages (HdTex.retain).
static func attach(level: Node) -> void:
	var keep := []
	for t in [level.get("_tileset"), level.get("_trim_tiles"), level.get("_ice_tiles")]:
		if t is Texture2D and HdTex.is_hd(t):
			keep.append(t)
	HdTex.retain(keep)
	var entries := entries_for(_enemy_scripts(level))
	queued = entries.size()
	HdDraw.prewarm(entries)
	var n := new()
	n.name = "HdPrewarm"
	level.add_child(n)


## Every [key, painter] pair for the shared sources plus the given enemy scripts.
static func entries_for(enemy_scripts: Array) -> Array:
	var out := []
	for path in SOURCES:
		out.append_array(load(path).prewarm_entries())
	for path in ENEMY_SOURCES:
		if path in enemy_scripts:
			out.append_array(load(path).prewarm_entries())
	return out


## Script paths of the enemies `level` will spawn: every glyph of its ENEMIES table
## (and every @def of one) that occurs in the map. Reads level.gd's helpers only.
static func _enemy_scripts(level: Node) -> Array:
	var out := []
	var table = level.get("ENEMIES")
	var spans = level.get("_spans")
	if not (table is Dictionary and spans is Dictionary and level.has_method("_glyphs_for")):
		return ENEMY_SOURCES.duplicate()
	for g in table:
		var path: String = (table[g][0] as Script).resource_path
		if path in out:
			continue
		for glyph in level._glyphs_for(g):
			if spans.has(glyph):
				out.append(path)
				break
	return out


func _process(_delta: float) -> void:
	if HdDraw.prewarm_step(BUDGET_USEC) == 0:
		queue_free()
