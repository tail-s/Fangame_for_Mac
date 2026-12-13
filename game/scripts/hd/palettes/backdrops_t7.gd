extends RefCounted
## Per-stage colours of track T7a (backdrops training, prism_gecko, gravity_albatross, solar_fennec).
## Only that track edits this file (docs/hd/OWNERS.md). Read with HdPalette.pick(P,
## theme) or HdPalette.for_track("backdrops_t7", theme). HdPalette discovers this file, so
## tests/hd_kit_test.gd checks it with the reserved-hue rules of the tile palettes
## (every "cap" / "cap_dark" / "accent" / "signal*" key; scripts/hd/hd_palette.gd).

const P := {}
