class_name CaveGiIndex
extends Resource
## The VoxelGI boxes baked for a cave's cells (CaveGiBaker), shown one at a time round the
## camera by CaveGi. Saved as world/generated/caves/<cave>_cells/gi/index.tres. Parallel
## arrays, one entry per box.

## Each box's VoxelGIData file.
@export var paths: PackedStringArray = []
## Each box, in the cave's space.
@export var boxes: Array[AABB] = []
## The part of each box the camera is in when the box is the one to show (its column of
## cubes): x and z only, as position and size.
@export var cores: Array[Rect2] = []
## What each box was baked from (CaveGiBaker.box_key): the same at the next bake, it is kept.
@export var keys: PackedInt64Array = []


func add(path: String, box: AABB, core: Rect2, key: int) -> void:
	paths.append(path)
	boxes.append(box)
	cores.append(core)
	keys.append(key)


func size() -> int:
	return paths.size()


## The box to show for a camera at a place in the cave's space: the one whose core holds
## it (the box it is deepest inside, across); -1 outside every box. current: the box
## shown now, kept until another is better by more than `keep` metres, so standing on a
## border does not flicker. only: when not empty, the boxes that may be chosen.
func box_at(at: Vector3, current: int = -1, keep: float = 2.0, only: Dictionary[int, bool] = {}) -> int:
	var best: int = -1
	var best_inside: float = 0.0
	for k: int in boxes.size():
		if not only.is_empty() and not only.has(k):
			continue
		var inside: float = inside_across(k, at)
		if inside < 0.0:
			continue
		if k == current:
			inside += keep
		if best < 0 or inside > best_inside:
			best = k
			best_inside = inside
	return best


## How far inside box k a place is, measured across to its nearest side (x and z); negative
## outside the box (above or below it too).
func inside_across(k: int, at: Vector3) -> float:
	var box: AABB = boxes[k]
	if at.y < box.position.y or at.y > box.end.y:
		return -1.0
	return minf(minf(at.x - box.position.x, box.end.x - at.x), minf(at.z - box.position.z, box.end.z - at.z))
