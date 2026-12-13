extends RefCounted
## Capture set "screens" (T1a, proof set; docs/hd/OWNERS.md "Proof"): the screens
## that show boss portraits and the HUD.
##   title.png                       title screen (title backdrop, heroes, menu)
##   select_training.png             stage select, first row (no boss: static feed)
##   select_<id>.png                 stage select on a boss stage: its portrait 2x
##   gallery_bosses.png              gallery, bosses tab: portrait 2x
##   cutin_<id>.png                  boss cut-in band holding: portrait 1x
##   boss_<id>.png                   boss room after the intro: boss HP bar + emblem
##   hud_left_<id>.png, hud_right_<id>.png   100 % crops of both HUD corners

const ORDER := 50
const BOSS := "solar_fennec"
## Stage-select rows grabbed (row index -> name), every boss counted as beaten so no row
## is locked.
const SELECT_ROWS := {0: "training", 1: "prism_gecko", 3: "solar_fennec"}


func run(hs: Node) -> void:
	var main: Node = hs.main
	main.show_title()
	await hs.frames(60)
	await hs.grab("title")
	Game.data["cleared"] = main.stages.map(func(s): return s.id)
	Game.set_flag("mid_event")
	main.show_select()
	await hs.frames(30)
	for row in SELECT_ROWS:
		main._menu.selected = row
		main._menu._refresh()
		await hs.frames(10)
		await hs.grab("select_%s" % SELECT_ROWS[row])
	main.show_gallery("bosses")
	await hs.frames(30)
	await hs.grab("gallery_bosses")
	main.show_title()
	await hs.frames(10)
	# Boss room: the cut-in while its band holds, then the fight with the HUD's boss bar.
	await hs.boss_room(BOSS, 30)
	await hs.grab("cutin_%s" % BOSS)
	await hs.frames(90)
	var img: Image = await hs.grab("boss_%s" % BOSS)
	var view := Game.view_size()
	hs.crop(img, "hud_left_%s" % BOSS, hs.view_px(Rect2(0, 0, 72, 96)))
	hs.crop(img, "hud_right_%s" % BOSS, hs.view_px(Rect2(view.x - 72, 0, 72, 96)))
