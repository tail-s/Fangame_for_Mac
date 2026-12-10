extends RefCounted
## HD WORLD house style: the numbers every converted element follows (game/docs/HD_WORLD.md
## explains them with pictures). Shared by the bake tools (tools/hd/) and the runtime
## drawing kit (scripts/hd/hd_draw.gd). Never hardcode these in a track's own file.
##
## Units are WORLD UNITS (one map tile is 16). On the target (MacBook Air 13",
## fullscreen 2940 x 1846 showing 384 x 241) one unit is about 7.66 device pixels.

## Texels per world unit of baked world art (tiles, devices, props): one 16-unit tile is
## 128 x 128 texels. Slightly above the target's 7.66 px / unit, so the art is always
## minified a little (never magnified), and mipmaps take over in smaller windows.
const WORLD_DENSITY := 8.0
## Texels per world unit for baked actor sprites (enemies, pickups) when a track bakes
## instead of drawing at runtime: same density, the rigs use 6 to 8.4.
const ACTOR_DENSITY := 8.0
## Atlas padding around every cell, texels, filled by extruding the cell's edge pixels:
## keeps bilinear filtering and mipmap levels 0..3 from reading a neighbour cell.
const ATLAS_PAD := 8

## Ink: the one outline colour of the world (the characters' outline navy).
const INK := Color("0a1326")
## Outline widths, world units. OUTLINE on the silhouette of anything solid or
## dangerous (tiles' exposed edges, actors, pickups, devices); DETAIL for inner
## lines, seams, cut-in panel lines; HAIR for the finest engraving (vents, grooves).
const OUTLINE := 0.5
const DETAIL := 0.25
const HAIR := 0.125
## Bevel (lit or shadowed band inside an exposed edge) and the cap of a floor surface.
const BEVEL := 0.75
const CAP := 2.0
## Corner rounding of exposed outer corners (tiles) and of plates.
const CORNER := 1.0

## Light comes from the upper left (screen space, y down), like the characters.
const LIGHT := Vector2(-0.6, -0.8)

## Tone steps (HD_WORLD.md §2.2), as Godot Color operations on the material's base:
##   shadow    = base.darkened(SHADOW)     = base.lerp(BLACK, 0.28)  (RGB, alpha kept)
##   light     = base.lightened(LIGHTEN)   = base.lerp(WHITE, 0.22)
##   highlight = base.lightened(HIGHLIGHT) = base.lerp(WHITE, 0.6)   crisp, HAIR..DETAIL
##               wide, only on edges facing LIGHT (top and left of flat forms; the
##               upper-left quarter arc of round forms)
## tone(base, step) below does exactly this; palettes may give explicit tones instead
## (dark / light / hi), which must stay within 0.05 of these.
const SHADOW := 0.28
const LIGHTEN := 0.22
const HIGHLIGHT := 0.6

## Glow levels (alpha of the additive halo at its centre, HdDraw.glow): AMBIENT for
## status lights and decoration, ACTIVE for pickups, hazards and devices that matter,
## SHOT for projectiles and muzzle flashes, BURST for explosions and big impacts.
## Colour: the ramp's mid tone (ramp[1]); falloff: HdDraw.soft_tex (1 -> 0.55 at 25 %
## of the radius -> 0.14 at 60 % -> 0 at the rim).
const GLOW_AMBIENT := 0.25
const GLOW_ACTIVE := 0.45
const GLOW_SHOT := 0.7
const GLOW_BURST := 0.9
## Halo radius as a multiple of the core's radius, and the cap on any halo's radius
## (world units; one 2940-px frame of overlapping big halos is fill-rate heavy).
const HALO_SCALE := 2.0
const HALO_MAX := 16.0
## Items smaller than this (core radius, units) or shorter-lived than HALO_MIN_LIFE
## seconds get no halo of their own: their core and trail carry the light.
const HALO_MIN_R := 1.5
const HALO_MIN_LIFE := 0.1

## Energy ramps [deep, mid, light, core] (core is near white). Player shots use
## AMBER / CYAN / the armor families (scripts/fx/armor_fx.gd); enemy shots use
## ENEMY (magenta-red, never used by the player) so they read apart on every stage.
const AMBER := [Color("c0621a"), Color("ffb43c"), Color("ffe08a"), Color("fffbea")]
const CYAN := [Color("0a7d93"), Color("2fe0f0"), Color("a8f7ff"), Color("ffffff")]
const ENEMY := [Color("9a1c4a"), Color("ff3d6e"), Color("ffa3bd"), Color("fff0f4")]
const HEAL := [Color("007a7e"), Color("17d9cf"), Color("9ff8ef"), Color("ffffff")]
const ENERGY := [Color("a8651c"), Color("f0b84a"), Color("ffe5a3"), Color("fffbea")]
const FIRE := [Color("fffbea"), Color("ffe08a"), Color("ffb43c"), Color("f06a28"), Color("b0302e"), Color("4a1f3a")]
const SMOKE := Color("3a4462")

## Device / prop steel (same family as level.gd STEEL), deep -> light.
const STEEL := [Color("0a1326"), Color("1a2540"), Color("3c5576"), Color("6a92b2"), Color("c4e0ef")]
## Hazard steel (spikes): light blade tones with a red-hot tip.
const BLADE := [Color("4d6684"), Color("9fb9cf"), Color("e3f1f8"), Color("ffffff")]
const HOT := [Color("8e1430"), Color("ff3b4f"), Color("ffa0a8")]

## Hue bands reserved for things that must pop on every stage (HD_WORLD.md §3.2): no
## stage cap, accent or trim colour may sit within RESERVED_HUE_GAP degrees of one
## while saturated (HSV s >= NEUTRAL_SAT). Desaturated colours do not count by hue but
## must stay below NEUTRAL_MAX_V (white is the core of every shot). tests/hd_kit_test.gd
## checks every palette. Shots and pickups share families on purpose (amber shot /
## ENERGY can, cyan shot / HEAL capsule): pickups are SOLID (inked, sit on the ground),
## shots are ENERGY (never inked, trail + halo).
const RESERVED := {"player_amber": AMBER, "player_cyan": CYAN, "enemy": ENEMY, "hot": HOT,
		"heal": HEAL, "energy": ENERGY}
const RESERVED_HUE_GAP := 25.0
const NEUTRAL_SAT := 0.35
const NEUTRAL_MAX_V := 0.88

## Value bands, relative luminance (Color.get_luminance) of the base tone, measured on
## the rendered frame (HD_WORLD.md §2.4). Each layer stays inside its band and the gaps
## keep "where can I stand" readable in a glance.
const BAND_BACKDROP_MAX := 0.16
const BAND_BACKWALL_MAX := 0.08
const BAND_FILL := Vector2(0.06, 0.2)
## A cap is at least this much lighter than the fill under it.
const CAP_OVER_FILL := 0.3
## Solid fill is at least this much lighter than the back wall beside it.
const FILL_OVER_BACK := 0.04

## Energy recipe (HD_WORLD.md §2.6): no ink; layers haze (ramp[0], soft) -> body
## (ramp[1]) -> lit inner (ramp[2]) -> white heart (ramp[3], soft edge); trail ribbon
## TRAIL_LEN x the body length; SPARKS per tier; halo on the additive layer.
## Tiers by damage: 0 tap, 1 mid, 2 full / special. [body length, halo radius, sparks]
const ENERGY_TIER := [[7.0, 5.0, 0], [10.0, 8.0, 3], [24.0, 14.0, 6]]
const TRAIL_LEN := 1.3
## Animation frames per second of cached effect frames (HdDraw.cached keys).
const FX_FPS := 30.0


## A tone step of `base` (step: -1 shadow, 1 light, 2 highlight, 0 base).
static func tone(base: Color, step: int) -> Color:
	match step:
		-1:
			return base.darkened(SHADOW)
		1:
			return base.lightened(LIGHTEN)
		2:
			return base.lightened(HIGHLIGHT)
	return base


## Smallest hue distance (degrees) from `c` to a reserved ramp's mid tone, or 360 when
## `c` is too desaturated to compete by hue.
static func reserved_clash(c: Color) -> Dictionary:
	if c.s < NEUTRAL_SAT:
		return {"ok": c.v <= NEUTRAL_MAX_V, "name": "white" if c.v > NEUTRAL_MAX_V else "", "gap": 360.0}
	var best := 360.0
	var who := ""
	for k in RESERVED:
		var r: Color = RESERVED[k][1]
		var d := absf(c.h - r.h) * 360.0
		d = minf(d, 360.0 - d)
		if d < best:
			best = d
			who = k
	return {"ok": best >= RESERVED_HUE_GAP, "name": who, "gap": best}
