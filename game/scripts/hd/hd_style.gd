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

## Tone steps: from a material's base, shadow = base.darkened(SHADOW), light =
## base.lightened(LIGHTEN), highlight = base.lightened(HIGHLIGHT) (crisp, thin, only on
## edges facing the light).
const SHADOW := 0.28
const LIGHTEN := 0.22
const HIGHLIGHT := 0.6

## Glow levels (alpha of the additive halo at its centre, HdDraw.glow): AMBIENT for
## status lights and decoration, ACTIVE for pickups, hazards and devices that matter,
## SHOT for projectiles and muzzle flashes, BURST for explosions and big impacts.
const GLOW_AMBIENT := 0.25
const GLOW_ACTIVE := 0.45
const GLOW_SHOT := 0.7
const GLOW_BURST := 0.9
## Halo radius as a multiple of the core's radius, by level.
const HALO_SCALE := 2.6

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
