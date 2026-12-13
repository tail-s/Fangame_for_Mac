extends RefCounted
## Capture set "open" (T1a, foundation): the training stage's opening screen with the
## player standing                                                          open.png

const IN_ALL := true
const ORDER := 10


func run(hs: Node) -> void:
	hs.main.start_stage("training")
	await hs.frames(60)
	hs.p()
	await hs.frames(30)
	print("hdshots: open idle draw calls %d" % Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	await hs.grab("open")
