extends RefCounted
## Boss portraits (art/portraits/<id>.png) for every screen that shows one: the boss
## cut-in (boss_cutin.gd), stage select (stage_select_panel.gd), the gallery
## (gallery_panel.gd) and the HUD boss emblem (hud.gd). Track T6 owns this file; the
## PNGs belong to the boss tracks (docs/hd/OWNERS.md "HD portraits").
##
## Every caller lays a portrait out in PORTRAIT UNITS: the portrait is BASE (80 x 56)
## units whatever its pixel size, so a screen keeps its rects and crops and only the
## texture gets denser. A portrait of BASE pixels (the 1x captures, autoshot.gd
## --portraits) is drawn exactly as before: display() returns it untouched, and the
## screen's own filter applies (nearest). A denser one (HD spec: 1280 x 896, 16 px per
## unit) is drawn through a CanvasTexture with linear mipmapped filtering, so it stays
## smooth at the 1x panel sizes and at the native view. Its import must have mipmaps
## (Atlas.save writes that .import).

const DIR := "res://art/portraits/"
## Size of a portrait in portrait units (and in pixels for a 1x portrait).
const BASE := Vector2i(80, 56)
## Pixels per portrait unit of an HD portrait (docs/hd/OWNERS.md portrait spec).
const HD_DENSITY := 16

## Raw texture -> display texture (CanvasTexture for dense portraits).
static var _display := {}


## The portrait texture of boss `id` (null when there is none).
static func load_tex(id: String) -> Texture2D:
	if id == "":
		return null
	var path := DIR + id + ".png"
	return load(path) if ResourceLoader.exists(path) else null


## The texture to draw for `tex`: itself when it is BASE pixels or smaller, else a
## cached CanvasTexture over it with linear mipmapped filtering.
static func display(tex: Texture2D) -> Texture2D:
	if tex == null or tex.get_width() <= BASE.x:
		return tex
	var key := tex.get_instance_id()
	if not _display.has(key):
		var ct := CanvasTexture.new()
		ct.diffuse_texture = tex
		ct.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		_display[key] = ct
	return _display[key]


## Texture pixels per portrait unit (1 for a 1x portrait, 16 for the HD spec).
static func texel_scale(tex: Texture2D) -> float:
	return 1.0 if tex == null else float(tex.get_width()) / BASE.x


## A rect given in portrait units (crops such as hud.gd BOSS_CROP) in `tex` pixels.
static func src_rect(tex: Texture2D, units: Rect2) -> Rect2:
	var k := texel_scale(tex)
	return Rect2(units.position * k, units.size * k)
