## Static access to the autoloads (Game, Audio) for gameplay scripts that also
## run inside `-s` test scripts, where autoload names are not compile-time globals.


static func node(autoload_name: String) -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(autoload_name) if tree != null else null


static func sfx(sfx_name: String, pitch := 1.0) -> void:
	var a := node("Audio")
	if a != null:
		a.sfx(sfx_name, pitch)


static func stop_sfx(sfx_name: String) -> void:
	var a := node("Audio")
	if a != null and a.has_method("stop_sfx"):
		a.stop_sfx(sfx_name)


## "Reduce flashes" option is off (bright flashes allowed).
static func flashes() -> bool:
	var g := node("Game")
	return g == null or g.settings.get("flashes", true)


## Calls `fn` whenever the visible game area changes (Game.view_changed: window
## resized, fullscreen toggled). The sizes themselves are static functions of
## scripts/autoload/game.gd (view_size(), frame_offset(), cover_rect()), which a
## script can preload and call without the autoload name.
static func on_view_changed(fn: Callable) -> void:
	var g := node("Game")
	if g != null and not g.view_changed.is_connected(fn):
		g.view_changed.connect(fn)
