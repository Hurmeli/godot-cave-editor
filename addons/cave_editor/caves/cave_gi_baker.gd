class_name CaveGiBaker
extends RefCounted
## Bakes VoxelGI boxes for a cave baked in cells: one box for each column of cubes that holds rock surface, the column
## plus MARGIN on every side, from the cave's lowest cube up to TOP under the grass. CaveGi
## shows the box whose column the camera is in, so there is always MARGIN of bounce light
## round it, and never more than two boxes at once (the engine draws at most 8, 2 a pixel).
##
## Needs a rendering device: VoxelGIData keeps its voxels in the RenderingServer, and the
## headless one keeps nothing. Run it in a window (addons/cave_editor/caves/bake_cave_gi.gd).
## Flat ground at y = 0 only: caves placed in the world (CaveRock.ground) are not done yet.

## Each box reaches this far past its column of cubes.
const MARGIN: float = 16.0
## The boxes' tops: under the grass, so no sunlit ground is inside one (a box holding
## some lit the cave under it).
const TOP: float = -1.0
## 128 voxels along a box's longest side: 0.5 m in a box 64 m across.
const SUBDIV: VoxelGI.Subdiv = VoxelGI.SUBDIV_128
## Raised whenever the baker changes what it makes, so every box is baked again.
const VERSION: int = 1


static func folder(rock: CaveRock) -> String:
	return CaveCellBaker.folder(rock) + "/gi"


static func index_path(rock: CaveRock) -> String:
	return folder(rock) + "/index.tres"


## The boxes for a cave's cells: [{"file", "box", "core", "cubes" (the numbers of the cells
## whose rock it reads), "key"}], in the order of their columns.
static func plan(cells: CaveCellIndex) -> Array[Dictionary]:
	var cubes: Dictionary[int, Vector3i] = {}  # cell number -> its cube
	var bottom: float = INF
	for k: int in cells.size():
		var file: String = cells.paths[k].get_file().get_basename()
		if not file.begins_with("cube_"):
			continue
		var parts: PackedStringArray = file.split("_")
		cubes[k] = Vector3i(int(parts[1]), int(parts[2]), int(parts[3]))
		bottom = minf(bottom, cells.bounds[k].position.y)
	var columns: Dictionary[Vector2i, bool] = {}
	for k: int in cubes:
		if cells.bounds[k].position.y < TOP:
			columns[Vector2i(cubes[k].x, cubes[k].z)] = true
	var order: Array[Vector2i] = columns.keys()
	order.sort()
	var found: Array[Dictionary] = []
	for column: Vector2i in order:
		var core := Rect2(Vector2(column) * CaveCellBaker.CUBE, Vector2.ONE * CaveCellBaker.CUBE)
		var across: Rect2 = core.grow(MARGIN)
		var box := AABB(Vector3(across.position.x, bottom, across.position.y), Vector3(across.size.x, TOP - bottom, across.size.y))
		var used: Array[int] = []
		for k: int in cubes:
			if cells.bounds[k].intersects(box):
				used.append(k)
		found.append({"file": "box_%d_%d" % [column.x, column.y], "box": box, "core": core, "cubes": used,
				"key": box_key(cells, box, used)})
	return found


## What a box is made from: itself and the bakes of the cubes it reads.
static func box_key(cells: CaveCellIndex, box: AABB, used: Array[int]) -> int:
	var parts: Array = [VERSION, SUBDIV, box]
	for k: int in used:
		var file: String = cells.paths[k].get_file().get_basename()
		parts.append([file, cells.keys.get(file, 0)])
	return hash(parts)


## Bakes the cave's boxes, only those whose key changed unless all. host: a node in the
## tree to hang the cubes under while they are read. Returns {"boxes", "baked", "kept",
## "seconds", "bytes"}, or {} when the cave has no cells.
static func bake(rock: CaveRock, host: Node, all: bool = false) -> Dictionary:
	if DisplayServer.get_name() == "headless":
		push_error("CaveGiBaker: needs a window (VoxelGI data is kept by the renderer); run without --headless")
		return {}
	var cells_path: String = CaveCellBaker.index_path(rock)
	if not ResourceLoader.exists(cells_path):
		push_error("CaveGiBaker: %s has no cells; bake them first (bake_caves.gd -- %s --cells)" % [rock.name, rock.name])
		return {}
	var cells: CaveCellIndex = ResourceLoader.load(cells_path, "", ResourceLoader.CACHE_MODE_REPLACE)
	var dir: String = folder(rock)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var old: CaveGiIndex = null
	if not all and ResourceLoader.exists(index_path(rock)):
		old = ResourceLoader.load(index_path(rock), "", ResourceLoader.CACHE_MODE_REPLACE)
	var began: int = Time.get_ticks_msec()
	var index := CaveGiIndex.new()
	var baked: int = 0
	var kept: int = 0
	var bytes: int = 0
	var holder := Node3D.new()
	host.add_child(holder)
	var loaded: Dictionary[int, Node] = {}  # cell number -> its cube, under the holder
	var kept_files: Dictionary[String, bool] = {"index.tres": true}
	for entry: Dictionary in plan(cells):
		var path: String = "%s/%s.res" % [dir, entry["file"]]
		kept_files[path.get_file()] = true
		var before: int = old.paths.find(path) if old != null else -1
		if before >= 0 and old.keys[before] == entry["key"] and FileAccess.file_exists(path):
			kept += 1
		else:
			# The cubes this box reads, keeping those the last box read too.
			var used: Array[int] = entry["cubes"]
			for k: int in loaded.keys():
				if not used.has(k):
					loaded[k].free()
					loaded.erase(k)
			for k: int in used:
				if not loaded.has(k):
					var cube: Node = (load(cells.paths[k]) as PackedScene).instantiate()
					holder.add_child(cube)
					loaded[k] = cube
			var box: AABB = entry["box"]
			var voxel := VoxelGI.new()
			voxel.subdiv = SUBDIV
			voxel.size = box.size
			holder.add_child(voxel)
			voxel.position = box.get_center()
			voxel.bake(holder)
			var data: VoxelGIData = voxel.data
			voxel.free()
			if data == null:
				push_error("CaveGiBaker: %s: no data for %s" % [rock.name, entry["file"]])
				continue
			data.interior = true  # no sky light: SDFGI's part, and it is off underground
			var err: Error = ResourceSaver.save(data, path, ResourceSaver.FLAG_COMPRESS)
			if err != OK:
				push_error("CaveGiBaker: could not save %s (%s)" % [path, error_string(err)])
				continue
			baked += 1
		bytes += FileAccess.get_file_as_bytes(path).size()
		index.add(path, entry["box"], entry["core"], entry["key"])
	holder.free()
	# Boxes of columns that are gone.
	for file: String in DirAccess.get_files_at(dir):
		if not kept_files.has(file):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(dir + "/" + file))
	var err: Error = ResourceSaver.save(index, index_path(rock))
	if err != OK:
		push_error("CaveGiBaker: could not save %s (%s)" % [index_path(rock), error_string(err)])
		return {}
	var stats: Dictionary = {"boxes": index.size(), "baked": baked, "kept": kept,
			"seconds": (Time.get_ticks_msec() - began) / 1000.0, "bytes": bytes}
	print("[cave gi] %s: %d boxes (%d baked, %d kept), %.1f s, %.1f MB" % [rock.name, index.size(), baked, kept,
			stats["seconds"], bytes / 1048576.0])
	return stats
