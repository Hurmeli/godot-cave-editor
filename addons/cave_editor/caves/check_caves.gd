extends SceneTree
## Checks the layout of drawn caves before baking (CaveLayoutCheck): passage slopes,
## widths and heights, passage ends off the floor they join, open ends, and thin rock
## between shapes and under the grass, from the shapes without noise. A second or two a
## cave; no bake needed. Every drawn cave under world/caves/, or only the ones named:
##   Godot_v4.7.2-stable_win64_console.exe --headless --path . -s res://addons/cave_editor/caves/check_caves.gd -- room_demo
##   ... -- room_demo --quick     (without the thin rock check)
## Exits 1 if a cave has a problem (notes, such as an open port, do not count).

func _initialize() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var quick_only: bool = args.has("--quick")
	var only: PackedStringArray = []
	for arg: String in args:
		if not arg.begins_with("--"):
			only.append(arg)
	var failed: bool = false
	var checked: int = 0
	var paths: Array[String] = CaveFiles.all()
	if not only.is_empty():
		paths.assign(Array(only).map(CaveFiles.path_of).filter(ResourceLoader.exists))
	for path: String in paths:
		var cave_name: String = path.get_file().get_basename()
		var cave: Node = (load(path) as PackedScene).instantiate()
		if cave is CaveRock and (not only.is_empty() or (cave as CaveRock).is_drawn()):
			var rock := cave as CaveRock
			var started: int = Time.get_ticks_msec()
			var found: Array[Dictionary] = CaveLayoutCheck.quick(rock) if quick_only else CaveLayoutCheck.run(rock)
			var problems: bool = CaveLayoutCheck.has_problems(found)
			print("[cave check] %s: %s (%.1f s)" % [cave_name, "ok" if found.is_empty() else
					"%d finding(s)%s" % [found.size(), "" if problems else ", notes only"],
					(Time.get_ticks_msec() - started) / 1000.0])
			for line: String in CaveLayoutCheck.describe(found):
				print("  " + line)
			failed = failed or problems
			checked += 1
		cave.free()
	if checked == 0:
		print("[cave check] no cave checked")
	quit(1 if failed or checked == 0 else 0)
