extends RefCounted
## HD WORLD textures at run time: loads baked world art (tools/hd/bake_world.gd,
## res://art/hd/) as CanvasTextures filtered LINEAR_WITH_MIPMAPS, so they stay smooth on
## the target and do not shimmer in small windows, while the project default (nearest)
## keeps every 1x texture that no track has converted looking exactly as before.
## Drawing a CanvasTexture with draw_texture_rect_region works like any Texture2D.
##
##   var tex := HdTex.get_tex("res://art/hd/devices/spikes.png")   # null if not baked
##   ci.draw_texture_rect_region(tex, Rect2(pos, Vector2(16, 16)), HdTex.cell_src(0, 0))
##
## Cells are on the atlas grid of tools/hd/atlas.gd: stride CELL + 2 * PAD.

const HdStyle = preload("res://scripts/hd/hd_style.gd")
const HdPalette = preload("res://scripts/hd/hd_palette.gd")

## Texels of one 16-unit cell.
const CELL := int(16 * HdStyle.WORLD_DENSITY)
const PAD := HdStyle.ATLAS_PAD
const TILES_DIR := "res://art/hd/tiles/"

static var _cache := {}


## The baked texture at `path` wrapped for linear + mipmap filtering; null when the file
## does not exist (the caller falls back to its 1x art).
static func get_tex(path: String) -> Texture2D:
	if _cache.has(path):
		return _cache[path]
	var out: CanvasTexture = null
	if ResourceLoader.exists(path):
		out = CanvasTexture.new()
		out.diffuse_texture = load(path)
		out.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		out.set_meta(&"hd_atlas", true)
	_cache[path] = out
	return out


## Drops cached tileset atlases (art/hd/tiles/) that are not in `keep` (textures from
## get_tex), so a playthrough holds only the current stage's tileset and trim atlases
## (about 10.6 MB of VRAM each with mipmaps) instead of every stage visited. Device and
## prop atlases are small and shared by every stage: they stay. Called at stage build
## (HdPrewarm.attach); a texture still referenced elsewhere stays alive until released.
static func retain(keep: Array) -> void:
	for path in _cache.keys():
		if String(path).begins_with(TILES_DIR) and not (_cache[path] in keep):
			_cache.erase(path)


## Number of cached textures (tests read it).
static func cache_size() -> int:
	return _cache.size()


## HD tileset of a theme, or null when the theme has not been converted yet.
static func tileset(theme: String) -> Texture2D:
	if not HdPalette.is_hd(theme):
		return null
	return get_tex(TILES_DIR + theme + ".png")


## Source rect (texels) of cell (col, row) of an atlas of `cell`-texel cells.
static func cell_src(col: int, row: int, cell := CELL) -> Rect2:
	var stride := cell + PAD * 2
	return Rect2(col * stride + PAD, row * stride + PAD, cell, cell)


## True for a texture this kit made (an HD atlas, tagged "hd_atlas" by get_tex): level.gd
## picks the padded cell grid by it. A CanvasTexture made anywhere else is NOT HD.
static func is_hd(tex: Texture2D) -> bool:
	return tex != null and tex.has_meta(&"hd_atlas")
