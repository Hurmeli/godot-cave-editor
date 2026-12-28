extends SceneTree
## Draws the pictures of each cave named after -- (CaveViews) into
## screenshots/cave_views/<name>/, headless, without baking:
##   Godot_v4.7.2-stable_win64_console.exe --headless --path . -s res://addons/cave_editor/caves/view_caves.gd -- gen_warren_breakdown_large_3_v2
## Several names may follow. --walls also runs the wall check and rings thin rock (it
## doubles the time). Exits 1 if a name is not a cave made of shapes (a CaveRock).

const OUT_DIR: String = "res://screenshots/cave_views"


func _initialize() -> void:
	var names: PackedStringArray = OS.get_cmdline_user_args()
	var walls: bool = names.has("--walls")
	names.erase("--walls")
	if names.is_empty():
		push_error("view_caves: name the caves after --, e.g. -- trial1 gen_small_1")
		quit(1)
		return
	var failed: bool = false
	for cave_name: String in names:
		var path: String = CaveFiles.path_of(cave_name)
		if not ResourceLoader.exists(path):
			push_error("view_caves: no cave %s (%s)" % [cave_name, path])
			failed = true
			continue
		var cave: Node = (load(path) as PackedScene).instantiate()
		if cave is CaveRock:
			var stats: Dictionary = CaveViews.draw(cave, "%s/%s" % [OUT_DIR, cave_name], walls)
			print(CaveViews.summary(cave_name, stats))
			print("[cave views]   in %s" % ProjectSettings.globalize_path("%s/%s" % [OUT_DIR, cave_name]))
		else:
			push_error("view_caves: %s is not made of shapes (its root is not a CaveRock)" % cave_name)
			failed = true
		cave.free()
	quit(1 if failed else 0)
