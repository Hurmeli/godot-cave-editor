extends SceneTree
## Draws the layout pictures of each drawn cave named after -- (CaveLayoutViews: a plan
## and passage profiles from the shapes themselves, with the layout check's findings)
## into screenshots/cave_layout/<name>/, headless, without sampling or baking:
##   Godot_v4.7.2-stable_win64_console.exe --headless --path . -s res://addons/cave_editor/caves/view_layout.gd -- room_demo
## Several names may follow. --thin adds the thin rock check to the findings (a second or
## three more). Prints the legend. Exits 1 if a name is not a cave made of shapes.

const OUT_DIR: String = "res://screenshots/cave_layout"


func _initialize() -> void:
	var names: PackedStringArray = OS.get_cmdline_user_args()
	var thin: bool = names.has("--thin")
	names.erase("--thin")
	if names.is_empty():
		push_error("view_layout: name the caves after --, e.g. -- room_demo")
		quit(1)
		return
	var failed: bool = false
	for cave_name: String in names:
		var path: String = CaveFiles.path_of(cave_name)
		if not ResourceLoader.exists(path):
			push_error("view_layout: no cave %s (%s)" % [cave_name, path])
			failed = true
			continue
		var cave: Node = (load(path) as PackedScene).instantiate()
		if cave is CaveRock:
			var rock := cave as CaveRock
			var started: int = Time.get_ticks_msec()
			var found: Array[Dictionary] = CaveLayoutCheck.run(rock) if thin else CaveLayoutCheck.quick(rock)
			var out: String = "%s/%s" % [OUT_DIR, cave_name]
			var drawn: Dictionary = CaveLayoutViews.draw(rock, out, found)
			print("[cave layout] %s: %.1f s (check %.1f, pictures %.1f), in %s" % [cave_name,
					(Time.get_ticks_msec() - started) / 1000.0,
					(Time.get_ticks_msec() - started) / 1000.0 - drawn["seconds"], drawn["seconds"],
					ProjectSettings.globalize_path(out)])
			for line: String in drawn["legend"]:
				print("  " + line)
		else:
			push_error("view_layout: %s is not made of shapes (its root is not a CaveRock)" % cave_name)
			failed = true
		cave.free()
	quit(1 if failed else 0)
