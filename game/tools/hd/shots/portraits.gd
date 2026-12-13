extends RefCounted
## Capture set "portraits" (T1a): an example of the HD portrait bake (docs/hd/OWNERS.md
## "HD portraits") on a boss as the game draws it today. A boss track bakes its own
## portraits the same way from its own set (tools/hd/shots/<track>.gd), after its HD
## painter is in:
##   godot --fixed-fps 60 --path game -- --hdshots=/abs/out --view=2940x1846 --hd-set=<track> --hd-write-portraits
## Here only <out>/portraits/<id>.png is written (no --hd-write-portraits: the 1x
## portraits in art/portraits/ stay until a boss track replaces its own).

const ORDER := 60
const BOSSES := ["solar_fennec"]


func run(hs: Node) -> void:
	for id in BOSSES:
		await hs.boss_room(id)
		await hs.save_portrait(id, hs.main.boss)
