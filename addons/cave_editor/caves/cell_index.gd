@tool
class_name CellIndex
extends Resource
## Every streamable cell of a world: where its scene is, the box it covers, and when it
## should be loaded. Written by the baker, read by the CaveStreamer. Parallel arrays, one entry
## per cell.
##
## Surface cells (terrain chunks, the top of a cave) are measured horizontally, so a
## player on a hill keeps the valley loaded, and are dropped when every position is deep
## underneath them. Interior cells (cave rooms) are measured in 3D.
##
## @tool, as is every index made from it: CaveRock reads one in the editor, where a script that is not
## gives its arrays back untyped, and typed code reading those crashes the editor or finds empty paths.

@export var paths: PackedStringArray = []
@export var bounds: Array[AABB] = []
@export var surface: Array[bool] = []
@export var load_radius: PackedFloat32Array = []
@export var unload_radius: PackedFloat32Array = []


func add(path: String, box: AABB, is_surface: bool, load_r: float, unload_r: float) -> void:
	paths.append(path)
	bounds.append(box)
	surface.append(is_surface)
	load_radius.append(load_r)
	unload_radius.append(unload_r)


func size() -> int:
	return paths.size()
