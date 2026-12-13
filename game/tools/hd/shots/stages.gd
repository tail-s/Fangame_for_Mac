extends RefCounted
## Capture set "stages" (T1a, proof set; docs/hd/OWNERS.md "Proof"): the opening
## screen of EVERY registered stage (one per tileset), the player standing at its spawn,
## HUD on                                                         stage_<id>.png

const ORDER := 40


func run(hs: Node) -> void:
	for s in hs.main.stages:
		hs.main.start_stage(s.id)
		await hs.frames(60)
		hs.p()
		await hs.frames(30)
		await hs.grab("stage_%s" % s.id)
