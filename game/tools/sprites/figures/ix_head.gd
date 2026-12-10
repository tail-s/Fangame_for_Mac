extends RefCounted
## IX's head in high resolution (phase 17), one per armor, drawn with HdRaster for the
## HD bodies traced from the design sheet (tools/sprites/trace/build_ix.gd). A
## three-quarter view facing right with the 32-bit era face of FaceKit (both eyes,
## sharp scowling eyes under a heavy lid, cyan iris, small nose, firm mouth, pointed
## chin) under IX's own angular helmet: faceted shell, a white brow band dropping in a
## V to a centre gem, an angular ear block with a light slit, the cheek guard down to
## the jaw, and each armor's helmet pieces:
##   neutral   white V-fin (a long blade swept back, a short one rising in front)
##   brave     purple swept fin and two purple rear blades
##   boost     green crystal wind fins sweeping back from the ear block
##   defense   orange horn pair and a heavier brow
##   ranger    thin antenna with a tip light, a visor slit along the brow band
##   ultimate  crown of cyan and violet crystals
## The sheet's own head is never used: no ear rings, no crest faceplate, not the
## original protagonist's face (DESIGN.md D5).
##
## Head space: FaceKit's units at scale 1, origin `o` = the bridge of the nose at eye
## height, x towards the face (right), y down. The helmet without its fins fills
## HELMET_BOX, the chin tip is CHIN. place() sizes and places a head from a drawing's
## head_box (the sheet head's size, measured) and head_at (the point under the chin).
## The sheet's heads differ in shape (Neutral's and Brave's wider than tall, the others
## taller than wide): place() keeps the face at one scale and fits the helmet to the box
## by stretching or squeezing only its dome (above WARP_Y) and the back of the helmet
## (behind WARP_X), so every armor's head box is the sheet's while the face, the brow
## band, the gem and the chin stay as drawn (_warp()).
##
##   IxHead.draw(r, o, armor, s)        the head on an HdRaster, `s` raster design units
##                                      per head unit
##   IxHead.neck(r, o, s)               the bodysuit neck the head turns on (drawn into
##                                      the torso, behind it)
##   IxHead.place(head_box, head_at)    {o, s_px, warp}: face origin (texels), texels per
##                                      head unit and the helmet's fit (see _warp())
##   IxHead.render(armor, density, size, head_box, head_at, outline, bare)
##                                      {head: Image, neck: Image, extras: [{name, img,
##                                      accessory}]} on canvases of `size`; extras are
##                                      head pieces that move on their own (Ranger's
##                                      antenna), with their art JSON accessory entry;
##                                      `bare`: the helmet without its fins, horns, crown
##                                      and antenna (what the sheet's head box measures)

const HdRaster = preload("res://tools/sprites/hd_raster.gd")
const FaceKit = preload("res://tools/sprites/figures/face_kit.gd")

## Box of the helmet without fins, crests and crystals (head units), and the chin tip.
const HELMET_BOX := Rect2(-8.8, -9.3, 15.5, 14.2)
const CHIN := Vector2(1.5, 4.9)
## The helmet's fit (head units): above WARP_Y (over the brow band and the gem) the dome
## is stretched or squeezed by ky, behind WARP_X (the ear block and the back of the
## helmet) by kx; the face, band, gem, cheek and chin in front of / under them keep
## their shape. The drawn helmet (outline, bevel and anti-aliasing) reaches PAD head
## units past HELMET_BOX on each side (measured on the bare renders, tools/sprites/trace/
## heads.gd), which the fit counts in.
const WARP_X := -3.0
const WARP_Y := -6.5
const PAD := Vector2(0.62, 0.52)
## Least share of face_unit()'s face size place() keeps (the fit takes the rest).
const FACE_KEEP := 0.975


## Texels per head unit of a head sized by its box's area alone (HELMET_BOX over the
## sheet head's box, no fit): the face size place() keeps to within FACE_KEEP.
static func face_unit(head_box: Rect2) -> float:
	return sqrt(head_box.size.x * head_box.size.y / (HELMET_BOX.size.x * HELMET_BOX.size.y))

## Fit of the head being drawn: [origin (raster units), scale, kx, ky]; set by draw().
static var _fit := [Vector2.ZERO, 1.0, 1.0, 1.0]
## Ranger's antenna: its root (the hinge it sways about) in head units, and its
## accessory entry for the art JSON (behind the head, carried by it, swung back by the
## pose's flow like SABLE's ponytail).
const ANTENNA_ROOT := Vector2(-6.6, -3.9)
const ANTENNA := {"layer": "head", "attach": "head", "move": "flow", "amount": -0.12}

## Ramps [line, shadow, base, light, highlight] per armor: the helmet shell, its white
## plates (brow band, fins), the light (gem, ear slit) and the armor's own colour (its
## helmet pieces), picked from the armor's head and body on the design sheet.
const WHITE := ["262c6a", "959ed8", "eef1fb", "ffffff", "ffffff"]
const CYAN := ["0c3a48", "1d8fa0", "3de0ee", "b8f8ff", "ffffff"]
const SUIT := ["080c24", "111838", "1a2450", "2a3672", "44529a"]
const PALETTES := {
	"neutral": {"shell": ["0d1648", "1f3496", "2a4cc4", "5276e6", "b0c6ff"], "light": CYAN, "own": WHITE},
	"brave": {"shell": ["0e1650", "22389e", "3454d2", "5c80ec", "b4c8ff"], "light": ["1e0c50", "5a34c4", "9a6cf4", "d0b8ff", "ffffff"],
		"gem": CYAN, "own": ["1e0c50", "4a2ab0", "7a4ee8", "a888ff", "e0d4ff"]},
	"boost": {"shell": ["0a0e2c", "1c2558", "303e88", "5262b4", "9aa6e0"], "light": ["10301a", "2e8a2a", "6ad04a", "b8f880", "f0ffe0"],
		"own": ["0e2a14", "2a7a2a", "58c040", "a4f070", "e4ffd0"]},
	"defense": {"shell": ["0a1448", "12308e", "1c44b8", "4470e0", "a8c0ff"], "light": ["4a1e08", "a8501c", "f08a3a", "ffc28a", "fff0dc"],
		"own": ["4a1e08", "a8501c", "f08a3a", "ffc28a", "fff0dc"]},
	"ranger": {"shell": ["0a1240", "182c84", "1f3ca6", "4a68d0", "a0b8f8"], "light": ["14464e", "2a9aa6", "6ee2ea", "d0fcfa", "ffffff"],
		"own": WHITE},
	"ultimate": {"shell": ["0c0838", "221a78", "3a2ea8", "6250d0", "b0a0f4"], "light": ["2a0c58", "6a34c0", "a46cf4", "d4b4ff", "fff0ff"],
		"gem": ["1a3a7a", "3c84d8", "7cd0ff", "ccf0ff", "ffffff"], "own": ["1a3a7a", "3c84d8", "7cd0ff", "ccf0ff", "ffffff"],
		"own2": ["2a0c58", "6030b0", "9a5cf0", "c8a0ff", "f0e4ff"]},
}
## Skin and eyes (FaceKit options); IX's eyes are cyan in every armor.
const FACE := {"skin": ["5a2e22", "cf9374", "f4c49e", "ffe2c6"], "iris": ["0c3a48", "1d8fa0", "3de0ee"],
		"scowl": 0.95, "lid": 1.2, "eye_w": 0.95, "eye_h": 0.92, "far_w": 0.8, "near_at": Vector2(0.6, 0.0),
		"look": Vector2(0.28, 0.06)}

## The V-fin (head units): the far blade rising from the gem, the near blade swept back
## over the dome; spines are the fold lines along them.
const FAR_FIN := [[1.2, -5.2], [2.2, -7.4], [4.9, -13.4], [4.6, -9.2], [3.6, -5.0]]
const FAR_SPINE := [[2.4, -5.6], [3.5, -9.0], [4.8, -13.0]]
const NEAR_FIN := [[2.0, -5.4], [0.0, -7.4], [-4.6, -10.6], [-9.4, -13.6], [-5.8, -9.4], [-2.6, -6.0], [-0.8, -4.2]]
const NEAR_SPINE := [[0.6, -5.4], [-4.4, -9.4], [-9.0, -13.3]]


static func _ramp(hexes: Array) -> Array:
	var out := []
	for t in hexes:
		out.append(Color(t))
	return out


## Head-space points ([x, y] or [x, y, 1] for a corner) to raster design units.
static func _pts(o: Vector2, s: float, pts: Array) -> Array:
	var out := []
	for p in pts:
		var q := _at(o, s, Vector2(p[0], p[1]))
		if (p as Array).size() > 2:
			out.append([q.x, q.y, p[2]])
		else:
			out.append([q.x, q.y])
	return out


static func _pv(o: Vector2, s: float, pts: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in pts:
		out.append(_at(o, s, Vector2(p[0], p[1])))
	return out


## Raster position of head-space point `p` drawn from origin `o` (the face origin, or a
## piece's own origin such as the ear block's), with the helmet's fit applied to the
## point's place on the whole head.
static func _at(o: Vector2, s: float, p: Vector2) -> Vector2:
	var head_o: Vector2 = _fit[0]
	var head_s: float = _fit[1]
	var h := (o - head_o) / head_s + p * (s / head_s)
	return head_o + _warp(h, _fit[2], _fit[3]) * head_s


## The helmet's fit on a head-space point (see WARP_X / WARP_Y).
static func _warp(h: Vector2, kx: float, ky: float) -> Vector2:
	var out := h
	if h.x < WARP_X:
		out.x = WARP_X + (h.x - WARP_X) * kx
	if h.y < WARP_Y:
		out.y = WARP_Y + (h.y - WARP_Y) * ky
	return out


## Angular shape: straight edges between the points (a corner everywhere).
static func _poly(r: HdRaster, o: Vector2, s: float, pts: Array, ramp: Array, opts := {}) -> void:
	r.poly(_pv(o, s, pts), ramp, opts)


## Shape with a curved outline through the points ([x, y, 1] = corner).
static func _curve(r: HdRaster, o: Vector2, s: float, pts: Array, ramp: Array, opts := {}) -> void:
	r.poly(HdRaster.smooth(_pts(o, s, pts), true, 5), ramp, opts)


## Flat tone painted only over what is already drawn (facets, cast shadows).
static func _shade(r: HdRaster, o: Vector2, s: float, pts: Array, col, opts := {}) -> void:
	var op := opts.duplicate()
	op["atop"] = true
	r.flat(_pv(o, s, pts), col if typeof(col) == TYPE_COLOR else Color(col), op)


static func _line(r: HdRaster, o: Vector2, s: float, pts: Array, width, col, opts := {}) -> void:
	var w = width
	if typeof(width) == TYPE_ARRAY:
		w = []
		for v in width:
			w.append(float(v) * s)
	else:
		w = float(width) * s
	r.stroke(_pv(o, s, pts), w, col if typeof(col) == TYPE_COLOR else Color(col), opts)


## Where the head goes on a drawing: texels per head unit, the helmet's fit and the face
## origin. The drawn helmet (outline included) gets exactly the sheet head's box, size
## and place: of the scales that allow the size and keep the face at least FACE_KEEP of
## its size before the fit (face_unit(): one scale from the box's area, as phase 17 first
## drew it; a smaller face reads as a boxy helmet), the one that stretches the dome and
## the back of the helmet least (in ratio) is taken, and the head sits with its box on
## the sheet head's (the chin then lands within about half a world unit of head_at, the
## point under the sheet's chin, which the neck covers). Returns {"o": Vector2 (texels),
## "s_px": float, "warp": Vector2(kx, ky)}.
static func place(head_box: Rect2, head_at: Vector2) -> Dictionary:
	var front := HELMET_BOX.end.x - WARP_X + PAD.x
	var back := WARP_X - HELMET_BOX.position.x
	var low := HELMET_BOX.end.y - WARP_Y + PAD.y
	var dome := WARP_Y - HELMET_BOX.position.y
	var s_min := face_unit(head_box) * FACE_KEEP
	var best := [INF, 1.0, 1.0, 1.0]
	# Texels per head unit from 2 to 12 in steps of 0.001 (the sheet heads need 4 to 6).
	for i in range(2000, 12000):
		var s := i / 1000.0
		if s < s_min:
			continue
		var kx := (head_box.size.x / s - front - PAD.x) / back
		var ky := (head_box.size.y / s - low - PAD.y) / dome
		if kx <= 0.0 or ky <= 0.0:
			continue
		var cost := pow(log(kx), 2.0) + pow(log(ky), 2.0)
		if cost < best[0]:
			best = [cost, s, kx, ky]
	var s_px: float = best[1]
	var warp := Vector2(best[2], best[3])
	# The fitted box in head units round the face origin, then the origin that puts its
	# centre on the sheet box's.
	var lo := _warp(HELMET_BOX.position, warp.x, warp.y) - PAD
	var hi := HELMET_BOX.end + PAD
	return {"o": head_box.get_center() - (lo + hi) * 0.5 * s_px, "s_px": s_px, "warp": warp}


## The head and the neck for one armor on canvases of `size` texels (the drawing's part
## canvas), at `density` texels per world unit. `outline`: the figure's outline colour;
## `bare`: the helmet without its fins, horns, crown and antenna (measuring).
static func render(armor: String, density: float, size: Vector2i, head_box: Rect2, head_at: Vector2,
		outline: Color, bare := false) -> Dictionary:
	var unit := density * 0.5  # texels per design unit (2 design units per world unit)
	var pl := place(head_box, head_at)
	var o_px: Vector2 = pl.o
	var s_px: float = pl.s_px
	var warp: Vector2 = pl.warp
	# Draw on a raster round the head only (whole texels from the canvas corner), then
	# copy it onto the canvas.
	var lo := (o_px + Vector2(-17.0, -24.0) * s_px).floor()
	var hi := (o_px + Vector2(12.0, 12.0) * s_px).ceil()
	var corner := Vector2i(int(lo.x), int(lo.y))
	var span := Vector2i(int(hi.x - lo.x), int(hi.y - lo.y))
	var o := (o_px - lo) / unit
	var s := s_px / unit
	var out := {"extras": []}
	var layers := ["head", "neck"]
	if armor == "ranger" and not bare:
		layers.append("antenna")
	for which in layers:
		var r := HdRaster.new(span.x / unit, span.y / unit, unit)
		_fit = [o, s, warp.x, warp.y]
		match which:
			"head":
				draw(r, o, armor, s, warp, bare)
			"neck":
				neck(r, o, s)
			"antenna":
				antenna(r, o, s, armor)
		r.finish(outline)
		var img := Image.create(size.x, size.y, false, Image.FORMAT_RGBA8)
		img.fill(Color(0, 0, 0, 0))
		var src := Rect2i(Vector2i.ZERO, Vector2i(mini(r.w, span.x), mini(r.h, span.y)))
		img.blit_rect(r.img, src, corner)
		if which == "antenna":
			var acc := ANTENNA.duplicate()
			var hinge := o_px + _warp(ANTENNA_ROOT, warp.x, warp.y) * s_px
			acc["hinge"] = [snappedf(hinge.x, 0.01), snappedf(hinge.y, 0.01)]
			out.extras.append({"name": "antenna", "img": img, "accessory": acc})
		else:
			out[which] = img
	return out


## Ranger's thin antenna (its own part, hinged at ANTENNA_ROOT on the head and swayed
## by the pose's flow): a rod rising up and back from the socket, a light at its tip.
static func antenna(r: HdRaster, o: Vector2, s: float, armor: String) -> void:
	var pal: Dictionary = PALETTES[armor]
	r.limb(_at(o, s, ANTENNA_ROOT), _at(o, s, Vector2(-10.8, -11.2)), 0.75 * s, 0.4 * s, _ramp(WHITE),
			{"bevel": 0.3, "line_w": 0.3})
	r.ellipse(_at(o, s, Vector2(-10.9, -11.4)), 0.75 * s, 0.75 * s, 0.0, _ramp(pal.light), {"bevel": 0.3, "line_w": 0.3})
	r.dot(_at(o, s, Vector2(-10.65, -11.7)), Color.WHITE, 0.22 * s)


## The bodysuit neck under the head, in the torso part behind its collar: when the head
## turns about the neck joint, this shows instead of a gap.
static func neck(r: HdRaster, o: Vector2, s: float) -> void:
	var dark := _ramp(SUIT)
	# A rounded column from under the jaw down into the collar.
	r.limb(_at(o, s, Vector2(-1.1, 0.8)), _at(o, s, Vector2(-0.8, 8.2)), 4.8 * s, 5.4 * s, dark, {"shade": 0.15})
	# Two ribs of the flexible suit.
	_line(r, o, s, [[-4.2, 4.2], [-1.0, 4.9], [2.0, 4.4]], 0.35, SUIT[4], {"alpha": 0.6})
	_line(r, o, s, [[-4.0, 6.2], [-1.0, 6.9], [2.2, 6.4]], 0.35, SUIT[4], {"alpha": 0.6})


## The whole head of `armor` with its face origin at `o` (raster design units), `s`
## design units per head unit.
static func draw(r: HdRaster, o: Vector2, armor: String, s: float, warp := Vector2.ONE, bare := false) -> Dictionary:
	_fit = [o, s, warp.x, warp.y]
	var pal: Dictionary = PALETTES[armor]
	var shell := _ramp(pal.shell)
	var white := _ramp(WHITE)
	var light := _ramp(pal.light)
	var gem := _ramp(pal.get("gem", pal.light))
	var own := _ramp(pal.own)
	if not bare:
		_rear(r, o, s, armor, pal)
	# Far cheek guard: the far side of the helmet showing past the face, cut square.
	_poly(r, o, s, [[3.4, -4.4], [6.3, -4.7], [6.7, -0.8], [6.1, 2.2], [4.7, 4.1], [3.2, 3.1]],
			_far(shell, 0.2), {"shade": 0.55})
	_line(r, o, s, [[5.5, -4.2], [5.9, -0.8], [5.4, 2.1], [4.4, 3.6]], 0.3, shell[3], {"alpha": 0.5})
	# Shell: an angular dome, flat planes meeting in ridges, swept back to the nape.
	_poly(r, o, s, [[5.9, -4.4], [5.5, -6.8], [2.8, -8.7], [-2.8, -9.3], [-6.6, -7.8], [-8.4, -4.6],
			[-8.4, 0.4], [-8.8, 2.6], [-7.6, 4.2], [-5.8, 4.1], [-2.2, 2.6], [1.8, 0.6], [3.4, -2.6]], shell,
			{"shade": 0.32})
	# Planes: the lit top plane, the side plane in base tone, the back plane in shadow
	# with the flared skirt at the nape; ridge lines between them.
	_shade(r, o, s, [[5.5, -6.8], [2.8, -8.7], [-2.8, -9.3], [-6.6, -7.8], [-5.0, -7.0], [-1.6, -7.6], [2.6, -7.0]],
			shell[3])
	_line(r, o, s, [[2.6, -7.0], [-1.6, -7.6], [-5.0, -7.0]], 0.3, shell[4], {"alpha": 0.85})
	_shade(r, o, s, [[-5.0, -7.0], [-6.6, -7.8], [-8.4, -4.6], [-8.4, 0.4], [-8.8, 2.6], [-7.6, 4.4], [-5.8, 4.3],
			[-6.4, -2.6]], shell[1])
	_line(r, o, s, [[-5.0, -7.1], [-5.8, -4.8], [-6.5, -2.4]], 0.3, shell[0], {"alpha": 0.85})
	_line(r, o, s, [[-8.4, 0.6], [-7.1, 1.2]], 0.32, shell[0], {"alpha": 0.8})
	_shade(r, o, s, [[-8.4, 0.6], [-7.1, 1.2], [-6.9, 3.0], [-8.8, 2.6]], shell[0], {"alpha": 0.35})
	# Vent slats at the back of the helmet.
	for k in 3:
		var y := -3.9 + k * 1.25
		_line(r, o, s, [[-7.9, y], [-6.9, y + 0.25]], 0.36, shell[0], {"alpha": 0.8})
	# Face in the opening under the brow band; the band's shadow falls across the brow.
	var face := FACE.duplicate()
	face["scale"] = s
	face["window"] = _pv(o, s, [[-7.5, -3.55], [0.75, -2.0], [7.0, -4.9], [7.0, 7.0], [-7.5, 7.0]])
	face["shadow"] = _pv(o, s, [[-7.5, -7.5], [7.5, -7.5], [7.5, -4.2], [0.75, -0.85], [-7.5, -2.5]])
	FaceKit.draw(r, o, face)
	# Near cheek guard: the side of the helmet comes forward to the near eye and down to
	# a point at the jaw.
	_poly(r, o, s, [[-7.0, -4.3], [-3.3, -3.6], [-2.85, -1.6], [-2.65, 1.2], [-1.6, 3.7], [-3.4, 4.6], [-5.8, 4.1],
			[-7.6, 1.8], [-7.8, -1.8]], shell, {"shade": 0.45})
	_line(r, o, s, [[-3.5, -3.3], [-3.05, -1.4], [-2.85, 1.3], [-2.0, 3.5]], 0.3, shell[3], {"alpha": 0.8})
	# Ear block: an angular box seen from the side, its narrow front face lit, a light
	# slit in a dark slot on the side face, vent cuts behind it.
	var e := o + Vector2(-5.6, -0.2) * s
	var side := _far(shell, 0.3)
	_poly(r, e, s, [[-2.7, -2.0], [-1.9, -2.9], [0.8, -3.1], [2.0, -2.4], [2.2, 1.9], [1.1, 2.9], [-2.2, 3.0],
			[-2.9, 1.8]], side, {"shade": 0.6, "bevel": 0.7})
	_shade(r, e, s, [[0.8, -3.1], [2.0, -2.4], [2.2, 1.9], [1.1, 2.9], [1.0, 2.6], [0.9, -2.7]], shell[3])
	_line(r, e, s, [[0.85, -2.95], [1.05, 2.75]], 0.3, side[0], {"alpha": 0.9})
	_line(r, e, s, [[-1.9, -2.75], [0.8, -2.95]], 0.28, shell[3], {"alpha": 0.8})
	_poly(r, e, s, [[-0.95, -2.0], [0.1, -2.15], [0.25, 2.05], [-0.8, 2.15]],
			_ramp(["04081a", "060c22", "0a1230", "0a1230", "0a1230"]), {"flat": true, "line": false})
	_poly(r, e, s, [[-0.72, -1.75], [-0.08, -1.85], [0.05, 1.8], [-0.6, 1.88]], light,
			{"shade": 2.0, "bevel": 0.25, "line_w": 0.2, "outline": false})
	_line(r, e, s, [[-0.36, -1.6], [-0.27, 1.6]], 0.3, light[4], {"alpha": 0.9})
	for k in 2:
		_line(r, e, s, [[-2.45, -0.5 + k * 1.2], [-1.75, -0.6 + k * 1.2]], 0.3, side[0], {"alpha": 0.85})
	_middle(r, o, s, armor, pal, bare)
	# Brow band: a white plate dropping in a V to the gem over the nose.
	# (Defense's heavier brow: the band's top edge sits higher.)
	var up := 0.7 if armor == "defense" else 0.0
	var band := [[-7.3, -5.0 - up], [0.9, -3.9 - up], [5.9, -6.45 - up], [6.25, -4.45], [0.75, -1.55], [-6.7, -3.1]]
	_poly(r, o, s, band, white, {"shade": 0.7, "bevel": 0.7})
	_line(r, o, s, [[-6.6, -4.2], [0.82, -2.5], [5.9, -5.1]], 0.3, white[1], {"alpha": 0.9})
	if armor == "ranger":
		# Visor slit along the band: a dark slot with a light line in it.
		_poly(r, o, s, [[-6.3, -3.85], [0.8, -2.35], [5.6, -4.85], [5.65, -4.35], [0.78, -1.95], [-6.2, -3.4]],
				_ramp(["06121a", "0a1a26", "0e2434", "143448", "1c4a60"]), {"flat": true, "line": false})
		_line(r, o, s, [[-5.8, -3.62], [0.8, -2.15], [5.3, -4.55]], 0.16, light[2], {"alpha": 0.95})
	# Gem in a dark setting at the point of the V: a pointed shield, the far half
	# foreshortened.
	_poly(r, o, s, [[0.9, -6.3], [2.45, -5.2], [2.3, -3.4], [0.85, -1.25], [-0.85, -3.4], [-1.05, -5.2]],
			[shell[0], shell[0], shell[0], shell[0], shell[0]], {"flat": true, "line": false})
	_poly(r, o, s, [[0.9, -5.85], [2.05, -5.0], [1.95, -3.45], [0.85, -1.7], [-0.5, -3.45], [-0.65, -5.0]], gem,
			{"bevel": 0.5, "line_w": 0.3})
	_shade(r, o, s, [[0.9, -5.85], [0.85, -1.7], [-0.5, -3.45], [-0.65, -5.0]], gem[1], {"alpha": 0.55})
	_line(r, o, s, [[0.9, -5.6], [0.86, -2.0]], 0.2, gem[4], {"alpha": 0.6})
	r.dot(_at(o, s, Vector2(1.35, -4.6)), Color.WHITE, 0.38 * s)
	_front(r, o, s, armor, pal)
	return FaceKit.anchors(o, {"scale": s})


## Ramp darkened for parts on the far side.
static func _far(rp: Array, amount := 0.2) -> Array:
	var out := []
	for c in rp:
		out.append((c as Color).darkened(amount))
	return out


## Crystal shard: a long angular blade from `a` to `tip`, `wa` wide at the root, with a
## lit face and a shadowed face split along its spine.
static func _shard(r: HdRaster, o: Vector2, s: float, a: Vector2, tip: Vector2, wa: float, ramp: Array, opts := {}) -> void:
	var d := (tip - a).normalized()
	var n := Vector2(-d.y, d.x)
	var mid := a.lerp(tip, 0.42)
	var pts := [[a.x - n.x * wa * 0.5, a.y - n.y * wa * 0.5], [mid.x - n.x * wa * 0.62, mid.y - n.y * wa * 0.62], [tip.x, tip.y],
			[mid.x + n.x * wa * 0.62, mid.y + n.y * wa * 0.62], [a.x + n.x * wa * 0.5, a.y + n.y * wa * 0.5]]
	_poly(r, o, s, pts, ramp, opts)
	# The half facing away from the light is the shadowed facet.
	var side := 1.0 if n.dot(Vector2(0.55, -0.85)) < 0.0 else -1.0
	_shade(r, o, s, [[a.x, a.y], [tip.x, tip.y], [mid.x + n.x * wa * 0.62 * side, mid.y + n.y * wa * 0.62 * side],
			[a.x + n.x * wa * 0.5 * side, a.y + n.y * wa * 0.5 * side]], ramp[1], {"alpha": 0.75})
	_line(r, o, s, [[a.x + d.x * wa * 0.3, a.y + d.y * wa * 0.3], [tip.x - d.x * wa * 0.6, tip.y - d.y * wa * 0.6]], 0.22,
			ramp[4], {"alpha": 0.7})


## Swept blade (fins): root edge a0-a1, out to the tip along a bent back edge.
static func _blade(r: HdRaster, o: Vector2, s: float, pts: Array, ramp: Array, spine: Array) -> void:
	_poly(r, o, s, pts, ramp, {"shade": 0.5, "bevel": 0.6})
	_line(r, o, s, spine, [0.28, 0.2, 0.05], ramp[1], {"alpha": 0.85})


## Pieces behind the shell.
static func _rear(r: HdRaster, o: Vector2, s: float, armor: String, pal: Dictionary) -> void:
	var own := _ramp(pal.own)
	match armor:
		"brave":
			# Two purple blades swept back from the back of the helmet.
			_blade(r, o, s, [[-6.2, -6.4], [-13.6, -9.6], [-11.2, -7.0], [-7.6, -3.8]], _far(own, 0.1),
					[[-7.0, -5.4], [-10.4, -7.6], [-13.0, -9.3]])
			_blade(r, o, s, [[-7.4, -2.6], [-14.2, -3.4], [-11.4, -1.0], [-7.8, 0.6]], _far(own, 0.18),
					[[-8.0, -1.3], [-11.0, -2.2], [-13.8, -3.3]])
		"boost":
			# Green crystal wind fins fanning back from behind the ear block.
			_shard(r, o, s, Vector2(-7.0, -3.4), Vector2(-15.2, -8.4), 2.2, _far(own, 0.12))
			_shard(r, o, s, Vector2(-7.4, -1.0), Vector2(-16.0, -3.0), 2.4, own)
			_shard(r, o, s, Vector2(-7.2, 1.4), Vector2(-14.0, 2.8), 2.0, _far(own, 0.2))
		"ultimate":
			# The back of the crown: crystals rising behind the dome.
			var cyan := _ramp(pal.own)
			var violet := _ramp(pal.own2)
			_shard(r, o, s, Vector2(-5.0, -6.8), Vector2(-11.4, -13.4), 2.4, _far(violet, 0.1))
			_shard(r, o, s, Vector2(-2.2, -7.6), Vector2(-4.4, -16.0), 2.6, _far(cyan, 0.08))
			_shard(r, o, s, Vector2(-6.4, -3.6), Vector2(-13.6, -6.2), 2.0, _far(violet, 0.2))
		"defense":
			# The far horn, partly behind the dome.
			_blade(r, o, s, [[3.0, -7.8], [5.6, -6.2], [7.8, -11.6], [5.6, -9.4]], _far(own, 0.18),
					[[4.4, -7.4], [5.8, -9.0], [7.5, -11.3]])


## Pieces between the ear block and the brow band (fins rooted at the gem).
static func _middle(r: HdRaster, o: Vector2, s: float, armor: String, pal: Dictionary, bare := false) -> void:
	var white := _ramp(WHITE)
	var own := _ramp(pal.own)
	if armor == "ranger":
		# The antenna's socket on the side of the helmet (the rod is its own part).
		_poly(r, o, s, [[-7.7, -4.5], [-6.1, -5.1], [-5.3, -4.0], [-6.7, -3.2]], white, {"bevel": 0.4, "line_w": 0.3})
	if bare:
		if armor == "defense":
			_defense_plate(r, o, s)
		return
	match armor:
		"neutral", "ranger", "boost":
			# V-fin: the far blade rising in front, the near blade swept back over the dome.
			_blade(r, o, s, FAR_FIN, _far(white, 0.14), FAR_SPINE)
			_blade(r, o, s, NEAR_FIN, white, NEAR_SPINE)
		"brave":
			# Purple swept fin over the dome, a white blade rising in front.
			_blade(r, o, s, FAR_FIN, _far(white, 0.14), FAR_SPINE)
			_blade(r, o, s, [[2.0, -5.4], [-0.2, -7.6], [-5.6, -11.2], [-11.0, -14.0], [-6.6, -9.6], [-2.8, -6.0],
					[-0.8, -4.2]], own, [[0.6, -5.4], [-5.0, -9.6], [-10.6, -13.7]])
		"defense":
			# The near horn: short, thick, curving forward off the front of the dome.
			_blade(r, o, s, [[-0.8, -8.0], [2.6, -7.4], [3.6, -12.8], [1.6, -10.4]], own,
					[[0.8, -8.2], [2.2, -10.4], [3.4, -12.4]])
			_defense_plate(r, o, s)
		"ultimate":
			# The front of the crown: crystals rising from the forehead.
			var cyan := _ramp(pal.own)
			var violet := _ramp(pal.own2)
			_shard(r, o, s, Vector2(2.6, -6.6), Vector2(6.2, -13.6), 2.4, cyan)
			_shard(r, o, s, Vector2(0.2, -6.0), Vector2(-7.6, -14.8), 2.6, violet)
			_shard(r, o, s, Vector2(1.4, -6.6), Vector2(1.4, -15.6), 2.2, cyan)


## Defense's second white plate over the forehead (the heavier brow).
static func _defense_plate(r: HdRaster, o: Vector2, s: float) -> void:
	_poly(r, o, s, [[-5.6, -6.0], [0.9, -5.4], [5.4, -7.4], [5.5, -6.0], [0.9, -4.0], [-6.0, -4.8]],
			_ramp(WHITE), {"shade": 0.7, "bevel": 0.6})


## Pieces in front of everything.
static func _front(_r: HdRaster, _o: Vector2, _s: float, _armor: String, _pal: Dictionary) -> void:
	pass
