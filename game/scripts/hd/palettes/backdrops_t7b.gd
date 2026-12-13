extends RefCounted
## Per-stage colours of track T7b (backdrops cryo_narwhal, terra_pangolin, pulse_cicada, final_eden_core).
## Only that track edits this file (docs/hd/OWNERS.md). Read with HdPalette.pick(P,
## theme) or HdPalette.for_track("backdrops_t7b", theme). HdPalette discovers this file, so
## tests/hd_kit_test.gd checks it with the reserved-hue rules of the tile palettes
## (every "cap" / "cap_dark" / "accent" / "signal*" key; scripts/hd/hd_palette.gd).

const P := {}
