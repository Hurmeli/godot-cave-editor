extends SceneTree
## Bakes the VoxelGI boxes (CaveGiBaker) of the caves named after --, which must be baked
## in cells already. In a window, not headless: VoxelGI data is kept by the renderer.
##   Godot_v4.7.2-stable_win64_console.exe --path . -s res://addons/cave_editor/caves/bake_cave_gi.gd -- deep_hall_test
## Only the boxes whose cubes changed; --all bakes every box again.
## Exits 1 if a cave could not be baked.

func _initialize() -> void:
	await process_frame  # the root is in the tree from the first frame
	var names: PackedStringArray = OS.get_cmdline_user_args()
	var all: bool = names.has("--all")
	names = PackedStringArray(Array(names).filter(func(a: String) -> bool: return not a.begins_with("--")))
	var failed: bool = names.is_empty()
	if names.is_empty():
		push_error("bake_cave_gi: name the caves to bake after --")
	for cave_name: String in names:
		var path: String = CaveFiles.path_of(cave_name)
		if not ResourceLoader.exists(path):
			push_error("bake_cave_gi: no cave named %s" % cave_name)
			failed = true
			continue
		var cave: Node = (load(path) as PackedScene).instantiate()
		if cave is CaveRock:
			failed = CaveGiBaker.bake(cave, root, all).is_empty() or failed
		cave.free()
	quit(1 if failed else 0)
