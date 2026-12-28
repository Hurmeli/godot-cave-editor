class_name CaveSky
extends RefCounted
## How far the sky is through the air (CaveField.sky_distance) over a whole cave baked in
## cubes (CaveCellBaker), worked out from each cube's air (a byte per grid point it owns)
## without the whole grid in memory as floats. Distances spread a cube at a time; where
## they cross a cube's face they go on in the neighbour, which is worked again, until
## nothing changes: the same distances as one spread over the whole grid. Then, as there,
## from the starts into the air the sky does not reach, counted from START_DISTANCE.

## See _open_from. At a cliff's foot it is about half.
const OPEN_SHARE: float = 0.35

var low: Vector3
var cell: float
var whole: Vector3i
## Per cube: its own grid points [lo, hi) in the whole grid, its air (1 air, 0 rock) and
## its distances (-1 not reached).
var ranges: Dictionary[Vector3i, Array] = {}
var air: Dictionary[Vector3i, PackedByteArray] = {}
var distance: Dictionary[Vector3i, PackedInt32Array] = {}


func _init(low_: Vector3, cell_: float, whole_: Vector3i) -> void:
	low = low_
	cell = cell_
	whole = whole_


## A cube's air: its own points [lo, hi), 1 where field (holding them) is air.
func add_cube(c: Vector3i, lo: Vector3i, hi: Vector3i, mask: PackedByteArray) -> void:
	ranges[c] = [lo, hi]
	air[c] = mask


## The own points' air of a field holding them (a padded grid, field.offset its place).
static func mask_of(field: CaveField, lo: Vector3i, hi: Vector3i) -> PackedByteArray:
	var mask := PackedByteArray()
	var size: Vector3i = hi - lo
	mask.resize(size.x * size.y * size.z)
	var n: int = 0
	for k: int in size.z:
		for j: int in size.y:
			for i: int in size.x:
				var p: Vector3i = lo - field.offset + Vector3i(i, j, k)
				mask[n] = 1 if field.values[field.index(p.x, p.y, p.z)] <= 0.0 else 0
				n += 1
	return mask


## A grid given as a whole: air_of(from, to) is the air of its points [from, to), as
## add_cube takes it. No distances yet.
static func of(low_: Vector3, cell_: float, whole_: Vector3i, air_of: Callable) -> CaveSky:
	var sky := CaveSky.new(low_, cell_, whole_)
	var first: Vector3i = sky.cube_of(Vector3i.ZERO)
	var last: Vector3i = sky.cube_of(whole_ - Vector3i.ONE)
	for cz: int in range(first.z, last.z + 1):
		for cy: int in range(first.y, last.y + 1):
			for cx: int in range(first.x, last.x + 1):
				var c := Vector3i(cx, cy, cz)
				var lo: Vector3i = CaveCellBaker._point_of(Vector3(c) * CaveCellBaker.CUBE, low_, cell_).clamp(Vector3i.ZERO, whole_)
				var hi: Vector3i = CaveCellBaker._point_of(Vector3(c + Vector3i.ONE) * CaveCellBaker.CUBE, low_, cell_).clamp(Vector3i.ZERO, whole_)
				if hi.x > lo.x and hi.y > lo.y and hi.z > lo.z:
					sky.add_cube(c, lo, hi, air_of.call(lo, hi))
	return sky


## The cube a whole-grid point is in.
func cube_of(g: Vector3i) -> Vector3i:
	return Vector3i(floori((low.x + g.x * cell) / CaveCellBaker.CUBE + 1e-6),
			floori((low.y + g.y * cell) / CaveCellBaker.CUBE + 1e-6),
			floori((low.z + g.z * cell) / CaveCellBaker.CUBE + 1e-6))


## The distance at a whole-grid point (-1: not reached, or rock, or outside).
func at(g: Vector3i) -> int:
	var c: Vector3i = cube_of(g)
	if not distance.has(c):
		return -1
	var lo: Vector3i = ranges[c][0]
	var size: Vector3i = (ranges[c][1] as Vector3i) - lo
	var p: Vector3i = g - lo
	return distance[c][p.x + size.x * (p.y + size.y * p.z)]


func is_air(g: Vector3i) -> bool:
	var c: Vector3i = cube_of(g)
	if not air.has(c):
		return false
	var lo: Vector3i = ranges[c][0]
	var size: Vector3i = (ranges[c][1] as Vector3i) - lo
	var p: Vector3i = g - lo
	return air[c][p.x + size.x * (p.y + size.y * p.z)] == 1


## Works the distances out: from the air on the grid's top layer, then from the starts
## (cave-space points) into what that leaves.
func spread(starts: PackedVector3Array) -> void:
	for c: Vector3i in air:
		var d := PackedInt32Array()
		d.resize(air[c].size())
		d.fill(-1)
		distance[c] = d
	var pending: Dictionary[Vector3i, PackedInt32Array] = {}  # c -> [local index, distance, ...]
	for c: Vector3i in air:
		var lo: Vector3i = ranges[c][0]
		var hi: Vector3i = ranges[c][1]
		if hi.y != whole.y:
			continue
		var size: Vector3i = hi - lo
		var seeds := PackedInt32Array()
		for k: int in size.z:
			for i: int in size.x:
				var n: int = i + size.x * (size.y - 1 + size.y * k)
				if air[c][n] == 1:
					seeds.append_array([n, 0])
		if not seeds.is_empty():
			pending[c] = seeds
	_run(pending, 0)
	pending.clear()
	for p: Vector3 in starts:
		var g := Vector3i(((p - low) / cell).floor())
		if g.x < 0 or g.z < 0 or g.x >= whole.x or g.z >= whole.z:
			continue
		for dj: int in [0, 1, -1, 2, -2]:
			var q := Vector3i(g.x, g.y + dj, g.z)
			if q.y >= 0 and q.y < whole.y and is_air(q):
				var c: Vector3i = cube_of(q)
				var lo: Vector3i = ranges[c][0]
				var size: Vector3i = (ranges[c][1] as Vector3i) - lo
				var r: Vector3i = q - lo
				if not pending.has(c):
					pending[c] = PackedInt32Array()
				pending[c].append_array([r.x + size.x * (r.y + size.y * r.z), CaveField.START_DISTANCE])
				break
	_run(pending, CaveField.START_DISTANCE)


## Works the distances out again as daylight goes: from every point that stands in the open,
## not only from the grid's top (the foot of a cliff is as light as its head).
func spread_daylight() -> void:
	var open: Array[PackedInt32Array] = _open_from()
	var pending: Dictionary[Vector3i, PackedInt32Array] = {}
	for c: Vector3i in air:
		var lo: Vector3i = ranges[c][0]
		var hi: Vector3i = ranges[c][1]
		var size: Vector3i = hi - lo
		var d := PackedInt32Array()
		d.resize(air[c].size())
		d.fill(-1)
		var seeds := PackedInt32Array()
		for z: int in range(lo.z, hi.z):
			for x: int in range(lo.x, hi.x):
				var from: int = open[z][x]
				# Up to here a neighbour may still be dark: it takes its distance from this one.
				var beside: int = from + 1
				beside = maxi(beside, open[z][x - 1] if x > 0 else 0)
				beside = maxi(beside, open[z][x + 1] if x < whole.x - 1 else 0)
				beside = maxi(beside, open[z - 1][x] if z > 0 else 0)
				beside = maxi(beside, open[z + 1][x] if z < whole.z - 1 else 0)
				for y: int in range(maxi(from, lo.y), hi.y):
					var n: int = x - lo.x + size.x * (y - lo.y + size.y * (z - lo.z))
					if y < beside:
						seeds.append_array([n, 0])
					else:
						d[n] = 0
		distance[c] = d
		if not seeds.is_empty():
			pending[c] = seeds
	_run(pending, 0)


## Per row z, per x: from which point up that column stands in the open. It has nothing over
## it, and round it, half as far as it is deep, OPEN_SHARE of the columns have not either:
## a cliff's foot does, the bottom of a narrow shaft does not.
func _open_from() -> Array[PackedInt32Array]:
	var lowest: Array[PackedInt32Array] = []  # nothing over it from here up
	lowest.resize(whole.z)
	var task: int = WorkerThreadPool.add_group_task(func(z: int) -> void:
		var row := PackedInt32Array()
		for x: int in whole.x:
			var y: int = whole.y
			while y > 0 and is_air(Vector3i(x, y - 1, z)):
				y -= 1
			row.append(y)
		lowest[z] = row, whole.z)
	WorkerThreadPool.wait_for_group_task_completion(task)
	var open: Array[PackedInt32Array] = []
	open.resize(whole.z)
	var step: int = maxi(roundi(1.0 / cell), 1)
	task = WorkerThreadPool.add_group_task(func(z: int) -> void:
		var row := PackedInt32Array()
		for x: int in whole.x:
			var from: int = whole.y
			while from > lowest[z][x]:
				var y: int = maxi(from - step, lowest[z][x])
				var round_it: float = clampf((whole.y - y) * 0.5, 2.0 / cell, 10.0 / cell)
				var clear: int = 0
				for k: int in 16:
					var out: Vector2 = Vector2.from_angle(k * TAU / 8.0) * round_it * (0.5 if k < 8 else 1.0)
					var at := Vector2i(clampi(x + roundi(out.x), 0, whole.x - 1), clampi(z + roundi(out.y), 0, whole.z - 1))
					clear += int(lowest[at.y][at.x] <= y)
				if clear < 16.0 * OPEN_SHARE:
					break
				from = y
			row.append(from)
		open[z] = row, whole.z)
	WorkerThreadPool.wait_for_group_task_completion(task)
	return open


## Spreads from the pending seeds, a cube at a time, until no cube has any. A point takes
## a distance when it has none, or a larger one of at least floor (the starts' spread
## goes only where the sky's did not).
func _run(pending: Dictionary[Vector3i, PackedInt32Array], floor_: int) -> void:
	while not pending.is_empty():
		var c: Vector3i = pending.keys()[0]
		var seeds: PackedInt32Array = pending[c]
		pending.erase(c)
		_spread_cube(c, seeds, floor_, pending)


func _spread_cube(c: Vector3i, seeds: PackedInt32Array, floor_: int, pending: Dictionary[Vector3i, PackedInt32Array]) -> void:
	var lo: Vector3i = ranges[c][0]
	var size: Vector3i = (ranges[c][1] as Vector3i) - lo
	var mask: PackedByteArray = air[c]
	var d: PackedInt32Array = distance[c]
	var plane: int = size.x * size.y
	# The seeds in order of distance, then level by level.
	var order: Array[Vector2i] = []
	for s: int in range(0, seeds.size(), 2):
		order.append(Vector2i(seeds[s], seeds[s + 1]))
	order.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.y < b.y)
	var s: int = 0
	var frontier := PackedInt32Array()
	var level: int = 0
	while s < order.size() or not frontier.is_empty():
		if frontier.is_empty():
			level = order[s].y
		while s < order.size() and order[s].y <= level:
			var n: int = order[s].x
			s += 1
			if mask[n] == 1 and (d[n] < 0 or (d[n] >= floor_ and d[n] > level)):
				d[n] = level
				frontier.append(n)
		var next := PackedInt32Array()
		var reach: int = level + 1
		for n: int in frontier:
			if d[n] != level:
				continue  # since reached by a shorter way
			var i: int = n % size.x
			var j: int = (n / size.x) % size.y
			var k: int = n / plane
			# Inside the cube by index steps (as CaveField._spread); over a face, -2.
			for m: int in [
					n - 1 if i > 0 else -2, n + 1 if i < size.x - 1 else -2,
					n - size.x if j > 0 else -2, n + size.x if j < size.y - 1 else -2,
					n - plane if k > 0 else -2, n + plane if k < size.z - 1 else -2]:
				if m >= 0 and mask[m] == 1 and (d[m] < 0 or (d[m] >= floor_ and d[m] > reach)):
					d[m] = reach
					next.append(m)
			if i > 0 and j > 0 and k > 0 and i < size.x - 1 and j < size.y - 1 and k < size.z - 1:
				continue
			# On the cube's face: on in the neighbour, if the grid goes on there.
			for axis: int in 6:
				var step := Vector3i.ZERO
				step[axis >> 1] = 1 if axis & 1 == 0 else -1
				var q := Vector3i(i, j, k) + step
				if q.x >= 0 and q.y >= 0 and q.z >= 0 and q.x < size.x and q.y < size.y and q.z < size.z:
					continue
				var g: Vector3i = lo + q
				if g.x < 0 or g.y < 0 or g.z < 0 or g.x >= whole.x or g.y >= whole.y or g.z >= whole.z:
					continue
				var other: Vector3i = c + step
				if not ranges.has(other):
					continue
				var other_lo: Vector3i = ranges[other][0]
				var other_size: Vector3i = (ranges[other][1] as Vector3i) - other_lo
				var r: Vector3i = g - other_lo
				var m: int = r.x + other_size.x * (r.y + other_size.y * r.z)
				var od: int = distance[other][m]
				if air[other][m] == 1 and (od < 0 or (od >= floor_ and od > reach)):
					if not pending.has(other):
						pending[other] = PackedInt32Array()
					pending[other].append_array([m, reach])
		frontier = next
		level = reach
