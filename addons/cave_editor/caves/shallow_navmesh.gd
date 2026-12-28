class_name ShallowNavmesh
extends RefCounted
## What the bakers of navmesh leave out for water: no creature swims,
## so none is baked where it is deeper than WADES, nor by lava (CaveLiquid.wades). Names nothing that needs
## an autoload (Player): the bakers are run as scripts of their own (-s), which have none.

## The deepest any creature walks into (metres): a goblin's chest (Wading.MOST for its height).
const WADES: float = 0.7


## Triangles (three corners each) less what lies deeper than `most`. depth(corner) says how deep
## each corner lies (metres; less than 0 on land); between corners it runs straight.
static func cut(faces: PackedVector3Array, depth: Callable, most: float = WADES) -> PackedVector3Array:
	var left := PackedVector3Array()
	for k: int in range(0, faces.size(), 3):
		var deep: Array[float] = [depth.call(faces[k]), depth.call(faces[k + 1]), depth.call(faces[k + 2])]
		if deep.max() <= most:
			left.append_array([faces[k], faces[k + 1], faces[k + 2]])
			continue
		if deep.min() >= most:
			continue
		var kept := PackedVector3Array()
		for i: int in 3:
			var next: int = (i + 1) % 3
			if deep[i] <= most:
				kept.append(faces[k + i])
			if (deep[i] <= most) != (deep[next] <= most):
				kept.append(faces[k + i].lerp(faces[k + next], (most - deep[i]) / (deep[next] - deep[i])))
		for i: int in range(1, kept.size() - 1):
			left.append_array([kept[0], kept[i], kept[i + 1]])
	return left


## A cave's triangles less what of them lies deeper than that in its water: only the bed's, not
## those of a passage further down. Of lava's, all that so much as touches it.
static func cut_beds(faces: PackedVector3Array, waters: Array[CaveLiquid]) -> PackedVector3Array:
	for water: CaveLiquid in waters:
		var pool: WaterPool = water.pool
		var level := func(at: Vector3) -> float: return water.position.y + pool.rise_at(at.x, at.z)
		var bed := PackedVector3Array()
		var rest := PackedVector3Array()
		for k: int in range(0, faces.size(), 3):
			var middle: Vector3 = (faces[k] + faces[k + 1] + faces[k + 2]) / 3.0
			var in_it := func(at: Vector3) -> bool: return pool.box().has_point(Vector2(at.x, at.z)) and pool.holds(at.x, at.z, level.call(at) - at.y)
			if in_it.call(middle) or water.wades() < 0.0 and (in_it.call(faces[k]) or in_it.call(faces[k + 1]) or in_it.call(faces[k + 2])):
				bed.append_array([faces[k], faces[k + 1], faces[k + 2]])
			else:
				rest.append_array([faces[k], faces[k + 1], faces[k + 2]])
		rest.append_array(cut(bed, func(corner: Vector3) -> float: return level.call(corner) - corner.y, water.wades()))
		faces = rest
	return faces
