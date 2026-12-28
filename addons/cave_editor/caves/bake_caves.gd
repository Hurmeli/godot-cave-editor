extends SceneTree
## Bakes every cave scene under world/caves/ (CaveFiles) whose root is a CaveRock (CaveBaker), or only
## the ones named after --:
##   Godot_v4.7.2-stable_win64_console.exe --headless --path . -s res://addons/cave_editor/caves/bake_caves.gd
##   ... -- trial1
## An example of the plugin's (addons/cave_editor/examples/) is baked when it is named.
## A level (named by its whole path, with res:// before it) has the caves in it baked that stand in a terrain (CaveRock.terrain).
## --cells bakes them in streamed cells instead (CaveCellBaker), only the cells whose shapes
## changed; --cells-all bakes every cell again.
## Exits 1 if a cave has rock thinner than its minimum, or could not be baked.

func _initialize() -> void:
	_go.call_deferred()


func _go() -> void:
	var only: PackedStringArray = OS.get_cmdline_user_args()
	var cells: bool = only.has("--cells") or only.has("--cells-all")
	var all_cells: bool = only.has("--cells-all")
	only = PackedStringArray(Array(only).filter(func(a: String) -> bool: return not a.begins_with("--")))
	var failed: bool = false
	var baked: int = 0
	var paths: Array[String] = CaveFiles.all()
	if not only.is_empty():
		paths.assign(Array(only).map(func(asked: String) -> String: return asked if asked.begins_with("res://") else CaveFiles.path_of(asked)))
	for path: String in paths:
		if not ResourceLoader.exists(path):
			push_error("bake_caves: no cave %s" % path)
			failed = true
			continue
		var scene: PackedScene = load(path)
		var cave: Node = scene.instantiate()
		if cave is CaveRock:
			var stats: Dictionary = CaveCellBaker.bake(cave, all_cells) if cells else CaveBaker.bake(cave)
			baked += 1
			failed = failed or _is_bad(cave, stats)
		else:
			CaveRock.misses_bakes = false
			root.add_child(cave)
			for frame: int in 3:  # the terrain's own _ready, and its collision
				await physics_frame
			for rock: Node in cave.find_children("*", "", true, false):
				if rock is CaveRock and (rock as CaveRock).on_terrain():
					baked += 1
					failed = _is_bad(rock, (rock as CaveRock).bake()) or failed
		cave.free()
	print("[cave bake] %d cave(s) baked%s, peak memory %d MB" % [baked, ", some failed" if failed else "",
			OS.get_static_memory_peak_usage() / 1048576])
	quit(1 if failed or baked == 0 else 0)


func _is_bad(cave: CaveRock, stats: Dictionary) -> bool:
	return stats.is_empty() or CaveWallCheck.fails(stats["thin_walls"], cave.min_wall) or not ResourceLoader.exists(stats["path"])
