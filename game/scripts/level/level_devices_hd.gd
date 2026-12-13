extends RefCounted
## HD WORLD drawing of a level's devices and hazards that level.gd draws itself (track
## T2 owns this file): spikes in all four orientations now; gates, doors, mirrors,
## water, updrafts and the other cell roles as T2 converts them. Device NODES
## (gate.gd, laser.gd, switch.gd, ...) draw themselves and are T2's too (their drawing
## code; docs/hd/OWNERS.md).
##
## level.gd calls in here for every device role, one line each, on EVERY stage (HD
## tileset or not): this file decides what to draw. A role not converted calls back
## level.gd's 1x body (`lv._draw_<role>_1x`), which draws exactly what the game drew
## before HD; `lv._hd` says whether the stage's tileset is HD (T2 may draw HD devices
## on every stage or only there: its choice). `ci` is the canvas item to draw on (a
## level chunk, or the level itself for arena doors); world units, the cell's top-left
## at `pos`. Read-only helpers of the level: cell, is_solid, _looks_solid, _in_water,
## params_at, reveal, arenas, _hd_pal, TILE.
##
## Roles (level.gd function -> here): _build -> setup, _draw_spikes -> draw_spikes,
## _draw_gate -> draw_gate, _draw_mirror -> draw_mirror, _draw_water -> draw_water,
## _draw_submerged -> draw_submerged, _draw_lowg -> draw_lowg, _draw_lift -> draw_lift,
## _draw_electric_edge -> draw_electric_edge, _draw_arena_door -> draw_arena_door.

const HdTex = preload("res://scripts/hd/hd_tex.gd")

const TILE := 16

var lv: Node2D


func _init(level: Node2D) -> void:
	lv = level


## Called by level._build (after level_tiles_hd.setup, so lv._hd is known) before
## anything is built: load device atlases, read palettes.
func setup(_theme: String) -> void:
	pass


## Spikes ('^' floor, 'A' ceiling, '[' / ']' walls): the baked HD cell (blades up from a
## hazard-striped plinth on the cell's bottom edge), turned so the plinth sits on the
## solid the strip is attached to.
func draw_spikes(ci: CanvasItem, pos: Vector2, side: Vector2i) -> void:
	if not lv._hd:
		lv._draw_spikes_1x(pos, side)
		return
	var tex := HdTex.get_tex("res://art/hd/devices/spikes.png")
	var angle: float = {Vector2i.DOWN: 0.0, Vector2i.UP: PI, Vector2i.LEFT: PI * 0.5, Vector2i.RIGHT: -PI * 0.5}[side]
	ci.draw_set_transform(pos + Vector2(TILE, TILE) / 2.0, angle)
	ci.draw_texture_rect_region(tex, Rect2(-Vector2(TILE, TILE) / 2.0, Vector2(TILE, TILE)), HdTex.cell_src(0, 0))
	ci.draw_set_transform(Vector2.ZERO)


## Sealed gate cell 'g' (solid until a cross-stage change opens it).
func draw_gate(_ci: CanvasItem, x: int, y: int, pos: Vector2) -> void:
	lv._draw_gate_1x(x, y, pos)


## Mirror '/' or '\' (`slash` for '/').
func draw_mirror(_ci: CanvasItem, pos: Vector2, slash: bool) -> void:
	lv._draw_mirror_1x(pos, slash)


## Water cell '~' (surface on top when the cell above is not water).
func draw_water(_ci: CanvasItem, x: int, y: int, pos: Vector2) -> void:
	lv._draw_water_1x(x, y, pos)


## A non-water, non-solid cell inside a body of water (tinted like the water).
func draw_submerged(_ci: CanvasItem, x: int, y: int, pos: Vector2) -> void:
	lv._draw_submerged_1x(x, y, pos)


## Low-gravity zone cell 'z'.
func draw_lowg(_ci: CanvasItem, x: int, y: int, pos: Vector2) -> void:
	lv._draw_lowg_1x(x, y, pos)


## Updraft (lift zone) cell '|'.
func draw_lift(_ci: CanvasItem, x: int, y: int, pos: Vector2) -> void:
	lv._draw_lift_1x(x, y, pos)


## Top strip of an electric floor cell 'e' with open air above (the cell itself is a
## wall tile; the zap is electric_floor.gd).
func draw_electric_edge(_ci: CanvasItem, x: int, y: int, pos: Vector2) -> void:
	lv._draw_electric_edge_1x(x, y, pos)


## Boss door of one arena (`a` = level.arenas[kind]: door_rect, closed), drawn on the
## level node itself (`ci` is the level).
func draw_arena_door(_ci: CanvasItem, a: Dictionary) -> void:
	lv._draw_arena_door_1x(a)
