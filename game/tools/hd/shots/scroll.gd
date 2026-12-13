extends RefCounted
## Capture set "scroll" (T1a, foundation): the training opening, the camera moved in 8
## sub-unit steps (0.37 units each): tile seams or bleeding show up as lines that come
## and go                                                           scroll_0..7.png

const IN_ALL := true
const ORDER := 30


func run(hs: Node) -> void:
	hs.main.start_stage("training")
	await hs.frames(60)
	await hs.place(Vector2(12 * 16, 17 * 16))
	var cam: Camera2D = hs.get_viewport().get_camera_2d()
	hs.get_tree().paused = true
	for i in 8:
		cam.offset = Vector2(i * 0.37, -i * 0.21)
		cam.force_update_scroll()
		await hs.get_tree().process_frame
		hs.shot("scroll_%d" % i)
	cam.offset = Vector2.ZERO
	hs.get_tree().paused = false
