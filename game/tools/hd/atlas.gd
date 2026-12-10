extends RefCounted
## HD WORLD atlas packing and saving (tools only). Every baked world texture goes
## through here so padding, extrusion and import settings are solved once:
##   - cells sit on a grid of stride cell + 2 * pad texels, each surrounded by `pad`
##     texels that repeat its own edge pixels (extrusion), so bilinear filtering and the
##     first mipmap levels never read a neighbour cell or transparent gutter (no seams
##     or bleeding while scrolling by fractions of a pixel);
##   - save() writes the PNG and makes sure its .import asks for mipmaps (filtering is
##     not an import setting in Godot 4: runtime code wraps the texture in a
##     CanvasTexture with LINEAR_WITH_MIPMAPS, see scripts/hd/hd_tex.gd).
## Runtime side: HdTex.cell_src(col, row, cell) gives the source rect of a cell.

const HdStyle = preload("res://scripts/hd/hd_style.gd")


## Packs `cells` (Images of cell x cell texels, row-major, `cols` per row).
static func pack(cells: Array, cols: int, cell: int, pad := HdStyle.ATLAS_PAD) -> Image:
	var rows := int(ceil(cells.size() / float(cols)))
	var stride := cell + pad * 2
	var out := Image.create(cols * stride, rows * stride, false, Image.FORMAT_RGBA8)
	out.fill(Color(0, 0, 0, 0))
	for i in cells.size():
		var img: Image = cells[i]
		img.convert(Image.FORMAT_RGBA8)
		var at := Vector2i((i % cols) * stride + pad, (i / cols) * stride + pad)
		out.blit_rect(img, Rect2i(0, 0, cell, cell), at)
		_extrude(out, Rect2i(at, Vector2i(cell, cell)), pad)
	return out


## Repeats the edge rows / columns of `r` outward by `pad` texels (corners too).
static func _extrude(img: Image, r: Rect2i, pad: int) -> void:
	var top := img.get_region(Rect2i(r.position.x, r.position.y, r.size.x, 1))
	var bottom := img.get_region(Rect2i(r.position.x, r.end.y - 1, r.size.x, 1))
	for k in range(1, pad + 1):
		img.blit_rect(top, Rect2i(0, 0, r.size.x, 1), Vector2i(r.position.x, r.position.y - k))
		img.blit_rect(bottom, Rect2i(0, 0, r.size.x, 1), Vector2i(r.position.x, r.end.y - 1 + k))
	var h := r.size.y + pad * 2
	var left := img.get_region(Rect2i(r.position.x, r.position.y - pad, 1, h))
	var right := img.get_region(Rect2i(r.end.x - 1, r.position.y - pad, 1, h))
	for k in range(1, pad + 1):
		img.blit_rect(left, Rect2i(0, 0, 1, h), Vector2i(r.position.x - k, r.position.y - pad))
		img.blit_rect(right, Rect2i(0, 0, 1, h), Vector2i(r.end.x - 1 + k, r.position.y - pad))


## Saves `img` to `res_path` (res://...png) with an .import that generates mipmaps,
## lossless. Keeps an existing .import's uid. Run `godot --headless --path game --import`
## afterwards.
static func save(img: Image, res_path: String) -> void:
	var abs := ProjectSettings.globalize_path(res_path)
	DirAccess.make_dir_recursive_absolute(abs.get_base_dir())
	img.save_png(abs)
	var imp := abs + ".import"
	var text := ""
	if FileAccess.file_exists(imp):
		text = FileAccess.get_file_as_string(imp)
		text = text.replace("mipmaps/generate=false", "mipmaps/generate=true")
	else:
		text = "[remap]\n\nimporter=\"texture\"\ntype=\"CompressedTexture2D\"\n\n[params]\n\n" \
				+ "compress/mode=0\nmipmaps/generate=true\nmipmaps/limit=-1\nprocess/fix_alpha_border=true\n"
	var f := FileAccess.open(imp, FileAccess.WRITE)
	f.store_string(text)
	f.close()
	print("saved %s (%dx%d)" % [res_path, img.get_width(), img.get_height()])
