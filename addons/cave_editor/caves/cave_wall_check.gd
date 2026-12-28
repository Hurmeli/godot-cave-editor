class_name CaveWallCheck
extends RefCounted
## Finds rock thinner than a minimum in a CaveField. SDFGI leaks light through thin walls,
## so every cave must pass this (never thinner than about 2 m).
##
## Thin rock only matters where the air on its two sides is far apart by any open way
## round: a 1 m wall between the sky and a tunnel 20 m in leaks light, but the knife edge
## where two passages fork, or the lip of the entrance, does not. So:
## 1. Every air point gets its distance from the sky through the air (a flood fill from the
##    top of the grid); air the sky cannot reach (a sealed room) gets none.
## 2. From every air point next to rock, rays go into the rock along 13 grid directions
##    (each wall is crossed from one side or the other). Where a ray comes out into air
##    again within the minimum, measured between the interpolated surfaces, and the two
##    air points are more than LEAK_PATH apart by air (or one of them is sealed), the
##    rock there is too thin.

## Air this much further from the sky on one side of a wall than on the other counts as
## a different space.
const LEAK_PATH: float = 8.0
## Findings closer than this are reported as one.
const CLUSTER: float = 2.0
## The minimum is a rule of thumb: a cave fails only if rock
## is under FAIL_SHARE of it somewhere, or thin in more than FAIL_PLACES places. Fewer
## and shallower thin places are reported and let through.
const FAIL_SHARE: float = 0.75
const FAIL_PLACES: int = 3
const DIRECTIONS: Array[Vector3i] = [
	Vector3i(1, 0, 0), Vector3i(0, 1, 0), Vector3i(0, 0, 1),
	Vector3i(1, 1, 0), Vector3i(1, -1, 0), Vector3i(0, 1, 1), Vector3i(0, 1, -1),
	Vector3i(1, 0, 1), Vector3i(1, 0, -1),
	Vector3i(1, 1, 1), Vector3i(1, 1, -1), Vector3i(1, -1, 1), Vector3i(1, -1, -1),
]


## Do these findings (find_thin_rock's) fail a cave whose minimum is min_thickness?
static func fails(thin: Array, min_thickness: float) -> bool:
	if thin.size() > FAIL_PLACES:
		return true
	for place: Dictionary in thin:
		if (place["thickness"] as float) < min_thickness * FAIL_SHARE:
			return true
	return false


## Returns one entry per place the rock is too thin: {position: Vector3 (cave space),
## thickness: float}, thinnest first. Empty if the cave passes.
static func find_thin_rock(field: CaveField, min_thickness: float) -> Array[Dictionary]:
	var size: Vector3i = field.size
	var values: PackedFloat32Array = field.values
	var sky: PackedInt32Array = field.sky_distance()
	var found: Dictionary[Vector3i, Dictionary] = {}
	var leak_steps: float = LEAK_PATH / field.cell

	for k: int in size.z:
		for j: int in size.y:
			for i: int in size.x:
				var a_index: int = field.index(i, j, k)
				var fa: float = values[a_index]
				if fa > 0.0 or fa < -2.0 * field.cell:
					continue  # rock, or air too far from rock for a ray to reach it at once
				var point := Vector3i(i, j, k)
				for direction: Vector3i in DIRECTIONS:
					for sign: int in [1, -1]:
						var d: Vector3i = direction * sign
						var q: Vector3i = point + d
						if not _inside(q, size) or values[field.index(q.x, q.y, q.z)] <= 0.0:
							continue
						var step: float = Vector3(d).length() * field.cell
						var max_steps: int = ceili(min_thickness / step) + 1
						var n: int = 1
						var last_rock: float = values[field.index(q.x, q.y, q.z)]
						var first_rock: float = last_rock
						var b := Vector3i(-1, -1, -1)
						while n <= max_steps:
							var r: Vector3i = point + d * (n + 1)
							if not _inside(r, size):
								break
							var fr: float = values[field.index(r.x, r.y, r.z)]
							if fr <= 0.0:
								b = r
								break
							last_rock = fr
							n += 1
						if b.x < 0:
							continue
						# Surfaces where the field crosses zero on each side.
						var fb: float = values[field.index(b.x, b.y, b.z)]
						var entry: float = step * (-fa) / (first_rock - fa)
						var exit: float = step * n + step * last_rock / (last_rock - fb)
						var thickness: float = exit - entry
						if thickness >= min_thickness:
							continue
						var sa: int = sky[a_index]
						var sb: int = sky[field.index(b.x, b.y, b.z)]
						var apart: bool = (sa < 0) != (sb < 0) or (sa < 0 and sb < 0) \
								or absi(sa - sb) > leak_steps
						if not apart:
							continue
						var where: Vector3 = field.position_of(i, j, k) + Vector3(d) * field.cell * (n + 1) * 0.5
						var key := Vector3i((where / CLUSTER).floor())
						if not found.has(key) or thickness < found[key]["thickness"]:
							found[key] = {"position": where, "thickness": thickness}
	var result: Array[Dictionary] = []
	for key: Vector3i in found:
		result.append(found[key])
	result.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return x["thickness"] < y["thickness"])
	return result


## The rays of find_thin_rock for a part of a cave's grid (a cell bake's cube,
## CaveCellBaker), which cannot know how far the sky is: from the air points from own_lo
## up to (not including) own_hi (in the part's grid), every ray through rock thinner than
## min_thickness, as [where, thickness, a, b] (a and b the air points at its ends, in the
## whole grid). The part's grid must reach min_thickness and a cell past its own points.
## thin_from_candidates then applies the sky rule over the whole cave's.
static func find_thin_candidates(field: CaveField, min_thickness: float, own_lo: Vector3i, own_hi: Vector3i) -> Array:
	var size: Vector3i = field.size
	var values: PackedFloat32Array = field.values
	var found: Array = []
	var lo: Vector3i = own_lo.max(Vector3i.ZERO)
	var hi: Vector3i = own_hi.min(size)
	for k: int in range(lo.z, hi.z):
		for j: int in range(lo.y, hi.y):
			for i: int in range(lo.x, hi.x):
				var fa: float = values[field.index(i, j, k)]
				if fa > 0.0 or fa < -2.0 * field.cell:
					continue
				var point := Vector3i(i, j, k)
				for direction: Vector3i in DIRECTIONS:
					for sign: int in [1, -1]:
						var d: Vector3i = direction * sign
						var q: Vector3i = point + d
						if not _inside(q, size) or values[field.index(q.x, q.y, q.z)] <= 0.0:
							continue
						var step: float = Vector3(d).length() * field.cell
						var max_steps: int = ceili(min_thickness / step) + 1
						var n: int = 1
						var last_rock: float = values[field.index(q.x, q.y, q.z)]
						var first_rock: float = last_rock
						var b := Vector3i(-1, -1, -1)
						while n <= max_steps:
							var r: Vector3i = point + d * (n + 1)
							if not _inside(r, size):
								break
							var fr: float = values[field.index(r.x, r.y, r.z)]
							if fr <= 0.0:
								b = r
								break
							last_rock = fr
							n += 1
						if b.x < 0:
							continue
						var fb: float = values[field.index(b.x, b.y, b.z)]
						var entry: float = step * (-fa) / (first_rock - fa)
						var exit: float = step * n + step * last_rock / (last_rock - fb)
						var thickness: float = exit - entry
						if thickness >= min_thickness:
							continue
						# Placed from the whole grid's origin, as find_thin_rock places it there.
						var grid_origin: Vector3 = field.origin if field.offset == Vector3i.ZERO else field.grid_origin
						var where: Vector3 = grid_origin + Vector3(field.offset + point) * field.cell \
								+ Vector3(d) * field.cell * (n + 1) * 0.5
						found.append([where, thickness, field.offset + point, field.offset + b])
	return found


## The thin places among find_thin_candidates' rays, with the sky distances over the whole
## cave (CaveSky): find_thin_rock's rule, so the answer is the whole cave's.
static func thin_from_candidates(candidates: Array, sky: CaveSky) -> Array[Dictionary]:
	var leak_steps: float = LEAK_PATH / sky.cell
	var found: Dictionary[Vector3i, Dictionary] = {}
	for candidate: Array in candidates:
		var thickness: float = candidate[1]
		var sa: int = sky.at(candidate[2])
		var sb: int = sky.at(candidate[3])
		var apart: bool = (sa < 0) != (sb < 0) or (sa < 0 and sb < 0) or absi(sa - sb) > leak_steps
		if not apart:
			continue
		var where: Vector3 = candidate[0]
		var key := Vector3i((where / CLUSTER).floor())
		if not found.has(key) or thickness < found[key]["thickness"]:
			found[key] = {"position": where, "thickness": thickness}
	var result: Array[Dictionary] = []
	for key: Vector3i in found:
		result.append(found[key])
	result.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return x["thickness"] < y["thickness"])
	return result


static func _inside(p: Vector3i, size: Vector3i) -> bool:
	return p.x >= 0 and p.y >= 0 and p.z >= 0 and p.x < size.x and p.y < size.y and p.z < size.z
