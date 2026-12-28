class_name WaterPool
extends Resource
## Still water that has found its own shore: poured in at one point at a given level, it spreads
## over a grid until rock or ground stops it. Where it reached, and how deep it is
## there. Poured from a cave's baked rock (from_faces, in the bake) or from the land's height
## (from_heights, when a level starts); drawn and asked by CaveWaterBody.

## What lies deeper than this (metres) is this deep: a hole in the rock under it, or no rock found.
const DEEPEST: float = 40.0
## The surface goes this many cells on past the water's edge, into the rock or the bank.
const INTO_SHORE: int = 2
## Where it falls steeper than this (metres down for a metre along) its surface can be drawn this fine (metres).
const STEEP: float = 0.3
const FINE: float = 0.5
## Someone this far under the bed is not in this water but in a cave below it (metres), and this
## far over the rock that roofs it, in one above it.
const UNDER_BED: float = 1.0
const OVER_ROOF: float = 0.3
## Under rock it goes on from cell to cell where at least this much of the two is open (metres).
const GAP: float = 0.2

## Where water falls in (churn): how many times as far as the fall is wide it runs out from there,
## how far it is white, and how fast it runs at the fall's edge (m/s).
const CHURNS: float = 6.0
const WHITE_TO: float = 4.5
const OUT: float = 1.5

## All that is kept cell by cell.
const TABLES: Array[StringName] = [&"depths", &"roofs", &"downs", &"rises", &"flows", &"whites", &"opens", &"courses"]

## The surface's height, and the grid: its corner (x, z), its cells' width and how many.
@export var level: float = 0.0
@export var corner := Vector2.ZERO
@export var cell: float = 0.25
@export var across: int = 0
@export var along: int = 0
## Over each cell's middle, row by row (z): how deep the water is, or, dry, how far the ground is
## over it (negative; -1 for rock).
@export var depths: PackedFloat32Array = []
## Whether it ran out over the grid's edge: poured in where nothing holds it.
@export var spilled: bool = false
## Where it goes on under rock (a cave's flooded passages, the hollow under a bank); none if it
## nowhere does. Over each cell's middle: how far under the surface that rock is, 0 where there is
## air over the water, and how deep the deepest water there lies (of a passage under a pool, say).
@export var roofs: PackedFloat32Array = []
@export var downs: PackedFloat32Array = []
## Of flowing water only (CaveRiverCourse); none for still water. Over each cell's middle: how far the surface
## is over `level` (metres), the current (x and z, m/s), and how white it is (0 to 1).
@export var rises: PackedFloat32Array = []
@export var flows: PackedVector2Array = []
@export var whites: PackedFloat32Array = []
## And how much of the open water's waves runs there (0 to 1); less than 0 where its surface is not
## drawn: past the edge it falls from.
@export var opens: PackedFloat32Array = []
## Of running lava only (CaveRiverCourse.courses): how far along its course each cell is, as if it ran at the same
## pace all the way (metres), and how far left of its middle; and that pace (m/s).
@export var courses: PackedVector2Array = []
@export var pace: float = 0.0
## Where water falls into it (churn): x, z, and how loud that is (0 to 1).
@export var falls: PackedVector3Array = []


## Poured into baked rock: triangles as a bake has them (three corners each, fronts clockwise).
## `reach`: the grid goes this far from the point on every side (metres). `shut_in`: the air over it
## is, so where it comes up elsewhere another water stands higher and is not this one. `below`: such
## pools further down, which keep what is theirs (CaveWater.shut_in). `leaves`: says of a stretch of air (its floor and
## its roof) at (x, z) that this water does not go there: a river takes it on (CaveRiver.leads_off).
static func from_faces(at: Vector3, faces: PackedVector3Array, reach: float, cell_: float = 0.25, shut_in: bool = false, below: Array[WaterPool] = [],
		leaves: Callable = Callable()) -> WaterPool:
	var pool := _grid(at, reach, cell_)
	var n: int = pool.across
	# Between which cells' middles there is rock at the water's level: going along x, and along z.
	var walls_x := PackedByteArray()
	var walls_z := PackedByteArray()
	walls_x.resize(n * n)
	walls_z.resize(n * n)
	for k: int in pool._near(faces, at.y):
		if maxf(faces[k].y, maxf(faces[k + 1].y, faces[k + 2].y)) > at.y:
			_wall(pool, _cut(faces[k], faces[k + 1], faces[k + 2], at.y), walls_x, walls_z)
	var levels := PackedFloat32Array()
	levels.resize(n * n)
	levels.fill(at.y)
	var start: Vector2i = pool.cell_at(at.x, at.z)
	var air: Dictionary[int, PackedVector2Array] = pool.met_by(faces, at.y)
	for other: WaterPool in below:
		pool._leave(air, other)
	var left: Dictionary[int, bool] = {}  # the cells on whose surface it does not go on
	for k: int in air if leaves.is_valid() else {}:
		var kept := PackedVector2Array()
		for stretch: Vector2 in air[k]:
			if not leaves.call(pool.middle(k % n, floori(float(k) / n)), stretch):
				kept.append(stretch)
			elif stretch.y > at.y:
				left[k] = true
		air[k] = kept
	pool.fill([start.y * n + start.x], levels, air, func(from: int, to: int) -> bool:
		if left.has(to):
			return false
		if absi(from - to) == 1:
			return walls_x[mini(from, to)] == 0
		return walls_z[mini(from, to)] == 0, not shut_in)
	return pool


## Takes out of the air over each cell (met_by) what another pool stands in.
func _leave(air: Dictionary[int, PackedVector2Array], other: WaterPool) -> void:
	var over: Rect2 = other.box()
	for k: int in air:
		var c: Vector2 = middle(k % across, floori(float(k) / across))
		if not over.has_point(c) or other.depth_at(c.x, c.y) <= 0.0:
			continue
		var kept := PackedVector2Array()
		for stretch: Vector2 in air[k]:
			if stretch.x >= other.level or not other.holds(c.x, c.y, other.level - (stretch.x + minf(stretch.y, other.level)) * 0.5):
				kept.append(stretch)
		air[k] = kept


## The triangles (their first corner's number) over or under the grid that reach under `top`.
func _near(faces: PackedVector3Array, top: float) -> PackedInt32Array:
	var found := PackedInt32Array()
	var low: Vector2 = corner
	var high: Vector2 = box().end
	for k: int in range(0, faces.size(), 3):
		var a: Vector3 = faces[k]
		var b: Vector3 = faces[k + 1]
		var c: Vector3 = faces[k + 2]
		if minf(a.y, minf(b.y, c.y)) <= top and maxf(a.x, maxf(b.x, c.x)) >= low.x and minf(a.x, minf(b.x, c.x)) <= high.x \
				and maxf(a.z, maxf(b.z, c.z)) >= low.y and minf(a.z, minf(b.z, c.z)) <= high.y:
			found.append(k)
	return found


## The air over each cell's middle in this rock, no higher than `top`: from the top down, each
## stretch's floor and its roof, INF for one that goes on up over `top`. A cell without any rock
## under `top` is not in it.
func met_by(faces: PackedVector3Array, top: float) -> Dictionary[int, PackedVector2Array]:
	var met: Dictionary[int, PackedVector2Array] = {}  # heights, and 1 for a floor, -1 for a roof
	for k: int in _near(faces, top):
		_meet(faces[k], faces[k + 1], faces[k + 2], top, met)
	var air: Dictionary[int, PackedVector2Array] = {}
	for cell_: int in met:
		var found: Array = Array(met[cell_])
		found.sort_custom(func(one: Vector2, other: Vector2) -> bool: return one.x > other.x)
		var stretches := PackedVector2Array()
		var roof: float = INF
		for at: Vector2 in found:
			if at.y < 0.0:
				roof = at.x
			elif not is_nan(roof):
				stretches.append(Vector2(at.x, roof))
				roof = NAN  # rock, down to the next roof
		air[cell_] = stretches
	return air


## Where a triangle lies over or under the cells' middles, no higher than `top`.
func _meet(a: Vector3, b: Vector3, c: Vector3, top: float, met: Dictionary[int, PackedVector2Array]) -> void:
	var p: Vector2 = Vector2(a.x, a.z)
	var q: Vector2 = Vector2(b.x, b.z)
	var r: Vector2 = Vector2(c.x, c.z)
	var twice: float = (q - p).cross(r - p)
	if absf(twice) < 1e-9:
		return
	var way: float = 1.0 if (c - a).cross(b - a).y > 0.0 else -1.0  # faces up: a floor
	var low: Vector2i = cell_at(minf(p.x, minf(q.x, r.x)), minf(p.y, minf(q.y, r.y)))
	var high: Vector2i = cell_at(maxf(p.x, maxf(q.x, r.x)), maxf(p.y, maxf(q.y, r.y)))
	for z: int in range(low.y, high.y + 1):
		for x: int in range(low.x, high.x + 1):
			var at: Vector2 = middle(x, z)
			var u: float = (at - p).cross(r - p) / twice
			var v: float = (q - p).cross(at - p) / twice
			if u < -1e-4 or v < -1e-4 or u + v > 1.0001:
				continue
			var y: float = a.y + u * (b.y - a.y) + v * (c.y - a.y)
			if y > top:
				continue
			var k: int = z * across + x
			if not met.has(k):
				met[k] = PackedVector2Array()
			met[k].append(Vector2(y, way))


## Lets it spread from these cells, over which there must be water: `levels` says how high it
## stands over each cell (-INF: none may), `air` what is open there (met_by). On its surface it goes
## from one cell to the next where `open` (from, to) lets it, or, if that is no callable, where
## neither's middle is in the rock; under rock wherever there is room. `comes_up`: from under rock
## into the open again too.
func fill(seeds: PackedInt32Array, levels: PackedFloat32Array, air: Dictionary[int, PackedVector2Array], open: Callable, comes_up: bool = true) -> void:
	# What is under water over each cell: the bed of its open water, NAN where rock is in the way
	# there, and the stretches wholly under it.
	var beds := PackedFloat32Array()
	beds.resize(depths.size())
	beds.fill(-INF)
	var roofed: Dictionary[int, PackedVector2Array] = {}
	for k: int in air:
		beds[k] = NAN
		for stretch: Vector2 in air[k]:
			if stretch.x >= levels[k]:
				continue
			if stretch.y > levels[k]:
				beds[k] = stretch.x
			else:
				if not roofed.has(k):
					roofed[k] = PackedVector2Array()
				roofed[k].append(stretch)
	var seen: Dictionary[Vector2i, bool] = {}  # the cell, and which of its roofed stretches; -1: the open water
	var todo: Array[Vector2i] = []
	for k: int in seeds:
		if not seen.has(Vector2i(k, -1)):
			seen[Vector2i(k, -1)] = true
			todo.append(Vector2i(k, -1))
	while not todo.is_empty():
		var here: Vector2i = todo.pop_back()
		var from: int = here.x
		var ask: bool = here.y < 0 and open.is_valid()
		var stretch: Vector2 = Vector2(beds[from], levels[from]) if here.y < 0 else roofed[from][here.y]
		for side: int in 4:
			var i: int = from % across + [1, -1, 0, 0][side]
			var j: int = floori(float(from) / across) + [0, 0, 1, -1][side]
			if i < 0 or j < 0 or i >= across or j >= along:
				spilled = true
				continue
			var to: int = j * across + i
			var on := Vector2i(to, -1)
			if not seen.has(on) and (comes_up or here.y < 0) and (open.call(from, to) if ask else air.has(to) and not is_nan(beds[to]) \
					and (here.y < 0 or minf(stretch.y, levels[to]) - maxf(stretch.x, beds[to]) > GAP)):
				seen[on] = true
				todo.append(on)
			for n: int in roofed[to].size() if roofed.has(to) else 0:
				on = Vector2i(to, n)
				if not seen.has(on) and minf(stretch.y, roofed[to][n].y) - maxf(stretch.x if not is_nan(stretch.x) else -INF, roofed[to][n].x) > GAP:
					seen[on] = true
					todo.append(on)
	for at: Vector2i in seen:
		if at.y < 0:
			depths[at.x] = clampf(levels[at.x] - beds[at.x], 0.01, DEEPEST) if not is_nan(beds[at.x]) else 0.01
			continue
		if roofs.is_empty():
			roofs.resize(depths.size())
			downs.resize(depths.size())
		var under: Vector2 = Vector2(levels[at.x], levels[at.x]) - roofed[at.x][at.y]  # its bed's depth, its roof's
		downs[at.x] = maxf(downs[at.x], under.x)
		if not seen.has(Vector2i(at.x, -1)) and (roofs[at.x] == 0.0 or under.y < roofs[at.x]):
			roofs[at.x] = maxf(under.y, 0.001)
			depths[at.x] = under.x


## Poured into a hollow of open land: height(x, z) gives the ground's.
static func from_heights(at: Vector3, height: Callable, reach: float, cell_: float) -> WaterPool:
	var pool := _grid(at, reach, cell_)
	var known: Dictionary[Vector2i, float] = {}
	var ground := func(c: Vector2i) -> float:
		if not known.has(c):
			known[c] = height.call(pool.corner.x + (c.x + 0.5) * cell_, pool.corner.y + (c.y + 0.5) * cell_)
		return known[c]
	var start: Vector2i = pool.cell_at(at.x, at.z)
	ground.call(start)
	pool._flood(start, func(_from: Vector2i, to: Vector2i) -> bool: return ground.call(to) < at.y)
	# The bank round it too, so that between a wet cell and a dry one the shore is where it is.
	for c: Vector2i in known:
		var k: int = c.y * pool.across + c.x
		pool.depths[k] = clampf(at.y - known[c], -1.0, DEEPEST) if pool.depths[k] > 0.0 else clampf(at.y - known[c], -1.0, -0.001)
	return pool


static func _grid(at: Vector3, reach: float, cell_: float) -> WaterPool:
	var pool := WaterPool.new()
	pool.level = at.y
	pool.cell = cell_
	pool.across = maxi(roundi(2.0 * reach / cell_), 1)
	pool.along = pool.across
	pool.corner = Vector2(at.x, at.z) - Vector2.ONE * pool.across * cell_ * 0.5
	pool.depths.resize(pool.across * pool.along)
	pool.depths.fill(-1.0)
	return pool


## From cell to cell wherever `open` (from, to) lets it; wet cells get a depth of 1 for now.
func _flood(start: Vector2i, open: Callable) -> void:
	var todo: Array[Vector2i] = [start]
	depths[start.y * across + start.x] = 1.0
	while not todo.is_empty():
		var here: Vector2i = todo.pop_back()
		for way: Vector2i in [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN, Vector2i.UP]:
			var next: Vector2i = here + way
			if next.x < 0 or next.y < 0 or next.x >= across or next.y >= along:
				spilled = true
				continue
			if depths[next.y * across + next.x] > 0.0 or not open.call(here, next):
				continue
			depths[next.y * across + next.x] = 1.0
			todo.append(next)


## Where a triangle crosses this height: the two ends (x, z), or nothing.
static func _cut(a: Vector3, b: Vector3, c: Vector3, height: float) -> PackedVector2Array:
	var ends := PackedVector2Array()
	for side: Array in [[a, b], [b, c], [c, a]]:
		var from: Vector3 = side[0]
		var to: Vector3 = side[1]
		if (from.y > height) != (to.y > height):
			var on: Vector3 = from.lerp(to, (height - from.y) / (to.y - from.y))
			ends.append(Vector2(on.x, on.z))
	return ends


## Marks the ways between cells' middles that a wall (two ends) stands across.
static func _wall(pool: WaterPool, ends: PackedVector2Array, walls_x: PackedByteArray, walls_z: PackedByteArray) -> void:
	if ends.size() < 2:
		return
	var a: Vector2 = (ends[0] - pool.corner) / pool.cell - Vector2.ONE * 0.5  # in cells, a middle at whole numbers
	var b: Vector2 = (ends[1] - pool.corner) / pool.cell - Vector2.ONE * 0.5
	for row: int in range(maxi(ceili(minf(a.y, b.y)), 0), mini(floori(maxf(a.y, b.y)), pool.along - 1) + 1):
		if a.y != b.y:
			var x: int = floori(lerpf(a.x, b.x, (row - a.y) / (b.y - a.y)))
			if x >= 0 and x < pool.across:
				walls_x[row * pool.across + x] = 1
	for column: int in range(maxi(ceili(minf(a.x, b.x)), 0), mini(floori(maxf(a.x, b.x)), pool.across - 1) + 1):
		if a.x != b.x:
			var z: int = floori(lerpf(a.y, b.y, (column - a.x) / (b.x - a.x)))
			if z >= 0 and z < pool.along:
				walls_z[z * pool.across + column] = 1


## The cell over (x, z), the nearest one outside the grid.
func cell_at(x: float, z: float) -> Vector2i:
	return Vector2i(clampi(floori((x - corner.x) / cell), 0, across - 1), clampi(floori((z - corner.y) / cell), 0, along - 1))


## The middle of a cell.
func middle(i: int, j: int) -> Vector2:
	return corner + Vector2(i + 0.5, j + 0.5) * cell


func box() -> Rect2:
	return Rect2(corner, Vector2(across, along) * cell)


## How deep it is at (x, z), blended between the cells' middles; 0 or less where there is none.
func depth_at(x: float, z: float) -> float:
	var at: Vector2 = (Vector2(x, z) - corner) / cell - Vector2.ONE * 0.5
	if at.x < 0.0 or at.y < 0.0 or at.x >= across - 1 or at.y >= along - 1:
		return -1.0
	var i: int = floori(at.x)
	var j: int = floori(at.y)
	var k: int = j * across + i
	return lerpf(lerpf(depths[k], depths[k + 1], at.x - i), lerpf(depths[k + across], depths[k + across + 1], at.x - i), at.y - j)


## Whether a point `under` metres under the surface at (x, z) is in it: not in a cave below its bed,
## nor in one over the rock that roofs it.
func holds(x: float, z: float, under: float) -> bool:
	var deep: float = depth_at(x, z)
	if deep <= 0.0 or under <= 0.0:
		return false
	if roofs.is_empty():
		return under < deep + UNDER_BED
	# Of the cells round it: the highest roof, the deepest bed.
	var at: Vector2i = Vector2i(((Vector2(x, z) - corner) / cell - Vector2.ONE * 0.5).floor())
	var roof: float = INF
	for k: int in [at.y * across + at.x, at.y * across + at.x + 1, (at.y + 1) * across + at.x, (at.y + 1) * across + at.x + 1]:
		if depths[k] > 0.0:
			roof = minf(roof, roofs[k])
			deep = maxf(deep, downs[k])
	return under > roof - OVER_ROOF and under < deep + UNDER_BED


## How far under the surface the rock over the water at (x, z) is, the lowest of the cells round it; 0
## where there is air over it.
func roof_at(x: float, z: float) -> float:
	if roofs.is_empty():
		return 0.0
	var at: Vector2i = Vector2i(((Vector2(x, z) - corner) / cell - Vector2.ONE * 0.5).floor()).clamp(Vector2i.ZERO, Vector2i(across - 2, along - 2))
	var k: int = at.y * across + at.x
	return maxf(maxf(roofs[k], roofs[k + 1]), maxf(roofs[k + across], roofs[k + across + 1]))


## Whether there is air over the water in this cell.
func open_to_air(k: int) -> bool:
	return depths[k] > 0.0 and (roofs.is_empty() or roofs[k] == 0.0)


func flowing() -> bool:
	return not flows.is_empty()


## How far the surface at (x, z) is over `level`.
func rise_at(x: float, z: float) -> float:
	return _between(rises, x, z) if not rises.is_empty() else 0.0


## How much of the open water's waves runs at (x, z).
func open_at(x: float, z: float) -> float:
	return _between(opens, x, z) if not opens.is_empty() else 1.0


## Blended between the cells' middles, beyond the outermost as there.
func _between(values: PackedFloat32Array, x: float, z: float) -> float:
	var at: Vector2 = ((Vector2(x, z) - corner) / cell - Vector2.ONE * 0.5).clamp(Vector2.ZERO, Vector2(across, along) - Vector2.ONE * 1.001)
	var i: int = floori(at.x)
	var j: int = floori(at.y)
	var k: int = j * across + i
	return lerpf(lerpf(values[k], values[k + 1], at.x - i), lerpf(values[k + across], values[k + across + 1], at.x - i), at.y - j)


## The current at (x, z), in its middle and at its surface; none where it is dry.
func flow_at(x: float, z: float) -> Vector2:
	if flows.is_empty() or not box().has_point(Vector2(x, z)):
		return Vector2.ZERO
	var at: Vector2 = ((Vector2(x, z) - corner) / cell - Vector2.ONE * 0.5).clamp(Vector2.ZERO, Vector2(across, along) - Vector2.ONE * 1.001)
	var i: int = floori(at.x)
	var j: int = floori(at.y)
	var k: int = j * across + i
	return flows[k].lerp(flows[k + 1], at.x - i).lerp(flows[k + across].lerp(flows[k + across + 1], at.x - i), at.y - j)


## Square metres of water, seen from above; of what lies under rock; and its deepest.
func area() -> float:
	var wet: int = 0
	for k: int in depths.size():
		wet += int(open_to_air(k))
	return wet * cell * cell


func roofed_area() -> float:
	var wet: int = 0
	for roof: float in roofs:
		wet += int(roof > 0.0)
	return wet * cell * cell


## How far a river's surface rises over `level`.
func highest() -> float:
	return Array(rises).max() if not rises.is_empty() else 0.0


func deepest() -> float:
	var most: float = 0.0
	for table: PackedFloat32Array in [depths, downs]:
		for deep: float in table:
			most = maxf(most, deep)
	return most


## Water falls into it at `at` (x, z), so wide (metres from the middle) and so loud (0 to 1): there it
## is white, and it runs out from there on all sides, still again some CHURNS times as far off.
func churn(at: Vector2, wide: float, loud: float) -> void:
	falls.append(Vector3(at.x, at.y, loud))
	_let_flow()
	for k: int in depths.size():
		var off: Vector2 = middle(k % across, floori(float(k) / across)) - at
		var far: float = off.length() / wide
		if depths[k] <= 0.0 or far > CHURNS:
			continue
		flows[k] += off.normalized() * OUT * (far if far < 1.0 else 1.0 / far) * (1.0 - smoothstep(CHURNS * 0.5, CHURNS, far))
		whites[k] = maxf(whites[k], 1.0 - smoothstep(0.8, WHITE_TO, far))


## Another water runs in or out along these places (x, z), each with its current and how white it is: this one
## goes on with both, less and less until `far` metres off.
func run_on(mouths: PackedVector2Array, currents: PackedVector2Array, white: PackedFloat32Array, far: float) -> void:
	if mouths.is_empty():
		return
	_let_flow()
	for k: int in depths.size():
		if depths[k] <= 0.0:
			continue
		var c: Vector2 = middle(k % across, floori(float(k) / across))
		var nearest: int = 0
		for n: int in mouths.size():
			if c.distance_squared_to(mouths[n]) < c.distance_squared_to(mouths[nearest]):
				nearest = n
		var much: float = 1.0 - smoothstep(0.0, far, c.distance_to(mouths[nearest]))
		flows[k] += currents[nearest] * much
		whites[k] = maxf(whites[k], white[nearest] * much)


## Still water gets the tables of one that flows.
func _let_flow() -> void:
	if flowing():
		return
	rises.resize(depths.size())
	flows.resize(depths.size())
	whites.resize(depths.size())
	if opens.is_empty():
		opens.resize(depths.size())
		opens.fill(1.0)


## Without the empty cells round it (a margin stays for the surface and for blending).
func trimmed() -> WaterPool:
	var low := Vector2i(across, along)
	var high := Vector2i.ZERO
	for j: int in along:
		for i: int in across:
			if depths[j * across + i] > 0.0:
				low = low.min(Vector2i(i, j))
				high = high.max(Vector2i(i, j))
	low = (low - Vector2i.ONE * (INTO_SHORE + 2)).max(Vector2i.ZERO)
	high = (high + Vector2i.ONE * (INTO_SHORE + 2)).min(Vector2i(across - 1, along - 1))
	var pool := WaterPool.new()
	pool.level = level
	pool.cell = cell
	pool.spilled = spilled
	pool.pace = pace
	pool.corner = corner + Vector2(low) * cell
	pool.across = high.x - low.x + 1
	pool.along = high.y - low.y + 1
	for table: StringName in TABLES:
		var all: Variant = get(table)
		if all.is_empty():
			continue
		var kept: Variant = all.slice(0, 0)
		for j: int in range(low.y, high.y + 1):
			kept.append_array(all.slice(j * across + low.x, j * across + high.x + 1))
		pool.set(table, kept)
	return pool


## The same water where a node with this transform puts it, in the world's x and z: moved, and
## turned by whole quarter turns (WorldSpec.quarter_turn).
func placed(place: Transform3D) -> WaterPool:
	var pool := WaterPool.new()
	pool.cell = cell
	pool.level = place.origin.y
	pool.spilled = spilled
	pool.pace = pace
	for fall: Vector3 in falls:
		var there: Vector3 = place * Vector3(fall.x, 0.0, fall.y)
		pool.falls.append(Vector3(there.x, there.z, fall.z))
	var here: Rect2 = box()
	var a: Vector3 = place * Vector3(here.position.x, 0.0, here.position.y)
	var b: Vector3 = place * Vector3(here.end.x, 0.0, here.end.y)
	pool.corner = Vector2(minf(a.x, b.x), minf(a.z, b.z))
	pool.across = roundi(absf(a.x - b.x) / cell)
	pool.along = roundi(absf(a.z - b.z) / cell)
	if place.basis.x.x > 0.5:
		for table: StringName in TABLES:
			pool.set(table, get(table))
		return pool
	pool.depths.resize(depths.size())
	pool.roofs.resize(roofs.size())
	pool.downs.resize(downs.size())
	pool.rises.resize(rises.size())
	pool.flows.resize(flows.size())
	pool.whites.resize(whites.size())
	pool.opens.resize(opens.size())
	pool.courses.resize(courses.size())
	var back: Transform3D = place.affine_inverse()
	for j: int in pool.along:
		for i: int in pool.across:
			var was: Vector3 = back * Vector3(pool.corner.x + (i + 0.5) * cell, 0.0, pool.corner.y + (j + 0.5) * cell)
			var c: Vector2i = cell_at(was.x, was.z)
			pool.depths[j * pool.across + i] = depths[c.y * across + c.x]
			if not roofs.is_empty():
				pool.roofs[j * pool.across + i] = roofs[c.y * across + c.x]
				pool.downs[j * pool.across + i] = downs[c.y * across + c.x]
			if flowing():
				var k: int = c.y * across + c.x
				var way: Vector3 = place.basis * Vector3(flows[k].x, 0.0, flows[k].y)
				pool.rises[j * pool.across + i] = rises[k]
				pool.flows[j * pool.across + i] = Vector2(way.x, way.z)
				pool.whites[j * pool.across + i] = whites[k]
				pool.opens[j * pool.across + i] = opens[k]
			if not courses.is_empty():
				pool.courses[j * pool.across + i] = courses[c.y * across + c.x]
	return pool


## Its depth as a picture, for the shaders, and how much of the waves runs there; under rock none.
func image() -> Image:
	var pairs := PackedFloat32Array()
	pairs.resize(depths.size() * 2)
	pairs.fill(1.0)
	for k: int in depths.size():
		pairs[k * 2] = depths[k] if depths[k] <= 0.0 or open_to_air(k) else -1.0
		if not opens.is_empty():
			pairs[k * 2 + 1] = opens[k]
	return Image.create_from_data(across, along, false, Image.FORMAT_RGF, pairs.to_byte_array())


## Its current as a picture: x and z (m/s), how white, how far the surface is over `level`.
func current() -> Image:
	var picture := Image.create_empty(across, along, false, Image.FORMAT_RGBAF)
	for k: int in flows.size():
		picture.set_pixel(k % across, floori(float(k) / across), Color(flows[k].x, flows[k].y, whites[k], rises[k]))
	return picture


## How far each cell is from the pool's edge, in it or beside it, as a picture (metres, `most` at most):
## what a shader can draw along the shore by. Where the ground slopes the edge lies where it comes up out
## of the pool, before a wall halfway between the cells.
func shore(most: float) -> Image:
	return Image.create_from_data(across, along, false, Image.FORMAT_RF, _to_shore(most).to_byte_array())


## The same for the rock beside it: how far off the pool is, 0 over it, and how high its surface is there
## (the world's y, that of the node it belongs to being `height`).
func bank(most: float, height: float) -> Image:
	var far: PackedFloat32Array = _to_shore(most)
	var pairs := PackedFloat32Array()
	pairs.resize(far.size() * 2)
	for k: int in far.size():
		pairs[k * 2] = 0.0 if open_to_air(k) else far[k]
		pairs[k * 2 + 1] = height + (rises[k] if not rises.is_empty() else 0.0)
	return Image.create_from_data(across, along, false, Image.FORMAT_RGF, pairs.to_byte_array())


func _to_shore(most: float) -> PackedFloat32Array:
	var far := PackedFloat32Array()
	far.resize(depths.size())
	far.fill(most)
	var reach: int = ceili(most / cell)
	for j: int in along - 1:
		for i: int in across - 1:
			var k: int = j * across + i
			for to: Vector2i in [Vector2i.RIGHT, Vector2i.DOWN]:
				var other: int = k + to.y * across + to.x
				if open_to_air(k) == open_to_air(other):
					continue
				var wet: float = depths[k] if open_to_air(k) else depths[other]
				var dry: float = depths[other] if open_to_air(k) else depths[k]
				var share: float = wet / (wet - dry) if dry > -1.0 and dry < 0.0 else 0.5
				var at: Vector2 = Vector2(i, j) + Vector2(to) * (share if open_to_air(k) else 1.0 - share)  # in cells
				for y: int in range(maxi(j - reach, 0), mini(j + reach + 2, along)):
					for x: int in range(maxi(i - reach, 0), mini(i + reach + 2, across)):
						var there: int = y * across + x
						far[there] = minf(far[there], Vector2(x, y).distance_to(at) * cell)
	return far


## Its courses as a picture.
func course() -> Image:
	return Image.create_from_data(across, along, false, Image.FORMAT_RGF, courses.to_byte_array())


## The surface at height 0: squares `step` cells wide over the water and INTO_SHORE of them past its
## edge. Where it flows, as far over that as it is, and its corners are the cells' middles: those are
## where the ground has its own, so that at a fall the two go down together. `finer`: how high it is in the
## world at (x, z), or NAN, if that is known between the cells too: where it falls, squares FINE wide follow that.
func surface(step: int = 1, finer: Callable = Callable()) -> ArrayMesh:
	var columns: int = ceili(float(across) / step)
	var rows: int = ceili(float(along) / step)
	var wet := PackedByteArray()
	wet.resize(columns * rows)
	for j: int in along:
		for i: int in across:
			if open_to_air(j * across + i):
				wet[floori(float(j) / step) * columns + floori(float(i) / step)] = 1
	var margin: int = maxi(ceili(float(INTO_SHORE) / step), 1)
	var maker := SurfaceMaker.new()
	maker.side = cell * step
	maker.corner = corner + Vector2.ONE * (cell * 0.5 if flowing() else 0.0)
	maker.pool = self
	var squares: Array[Vector2i] = []
	for j: int in rows:
		for i: int in columns:
			if _near_wet(wet, columns, rows, i, j, margin):
				squares.append(Vector2i(i, j))
	if finer.is_valid() and flowing() and maker.side > FINE:
		maker.finer = finer
		maker.parts = roundi(maker.side / FINE)
		maker.find_falls(squares)
	for square: Vector2i in squares:
		maker.add(square)
	return maker.mesh(flowing())


## What surface() makes its mesh of. Points are counted in the smaller squares' corners, `parts` to a square.
class SurfaceMaker:
	const AROUND: Array[Vector2i] = [Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1)]

	var pool: WaterPool
	var corner: Vector2
	var side: float
	var parts: int = 1
	var finer: Callable
	var _fine: Dictionary[Vector2i, bool] = {}  # the squares that are drawn in smaller ones
	var _numbers: Dictionary[Vector2i, int] = {}
	var _vertices := PackedVector3Array()
	var _indices := PackedInt32Array()
	var _exact := PackedByteArray()  # by point: whether it lies as high as `finer` says

	func find_falls(squares: Array[Vector2i]) -> void:
		var wanted: Dictionary[Vector2i, bool] = {}
		for square: Vector2i in squares:
			wanted[square] = true
		for square: Vector2i in squares:
			var most: float = -INF
			var least: float = INF
			for c: Vector2i in AROUND:
				var up: float = _coarse(_at((square + c) * parts))
				most = maxf(most, up)
				least = minf(least, up)
			if most - least <= STEEP * side:
				continue
			for y: int in range(-1, 2):
				for x: int in range(-1, 2):
					if wanted.has(square + Vector2i(x, y)):
						_fine[square + Vector2i(x, y)] = true

	func add(square: Vector2i) -> void:
		var first: Vector2i = square * parts
		if _fine.has(square):
			for y: int in parts:
				for x: int in parts:
					var c: Vector2i = first + Vector2i(x, y)
					_two(_point(c), _point(c + Vector2i(1, 0)), _point(c + Vector2i(1, 1)), _point(c + Vector2i(0, 1)))
			return
		# Beside smaller ones it has their points on that edge too, or the waves would open cracks there.
		var ring := PackedInt32Array()
		for k: int in 4:
			var from: Vector2i = first + AROUND[k] * parts
			var way: Vector2i = AROUND[(k + 1) % 4] - AROUND[k]
			var shared: bool = _fine.has(square + Vector2i(way.y, -way.x))
			for n: int in parts if shared else 1:
				ring.append(_point(from + way * n))
		if ring.size() == 4:
			_two(ring[0], ring[1], ring[2], ring[3])
			return
		var middle: int = _vertices.size()
		var at: Vector2 = corner + (Vector2(square) + Vector2.ONE * 0.5) * side
		_vertices.append(Vector3(at.x, _coarse(at), at.y))
		_exact.append(0)
		for k: int in ring.size():
			_indices.append_array([middle, ring[k], ring[(k + 1) % ring.size()]])

	func mesh(flows_: bool) -> ArrayMesh:
		var normals := PackedVector3Array()
		normals.resize(_vertices.size())
		normals.fill(Vector3.UP)
		for k: int in _vertices.size() if flows_ else 0:
			var at := Vector2(_vertices[k].x, _vertices[k].z)
			var height: Callable = _height if _exact[k] == 1 else _coarse
			var d: float = side / parts if _exact[k] == 1 else side
			normals[k] = Vector3(height.call(at + Vector2(-d, 0)) - height.call(at + Vector2(d, 0)), 2.0 * d, height.call(at + Vector2(0, -d)) - height.call(at + Vector2(0, d))).normalized()
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = _vertices
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_INDEX] = _indices
		var made := ArrayMesh.new()
		if not _vertices.is_empty():
			made.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		return made

	func _two(a: int, b: int, c: int, d: int) -> void:
		_indices.append_array([a, b, c, a, c, d])

	func _at(c: Vector2i) -> Vector2:
		return corner + Vector2(c) * side / parts

	func _coarse(at: Vector2) -> float:
		return pool.rise_at(at.x, at.y)

	func _height(at: Vector2) -> float:
		var up: float = finer.call(at.x, at.y)
		return _coarse(at) if is_nan(up) else up - pool.level

	## The point there; as high as `finer` says if every square round it is drawn in smaller ones.
	func _point(c: Vector2i) -> int:
		if _numbers.has(c):
			return _numbers[c]
		var exact: bool = not _fine.is_empty()
		for k: int in 4 if exact else 0:
			exact = exact and _fine.has(Vector2i((Vector2(c - AROUND[k]) / parts).floor()))
		var at: Vector2 = _at(c)
		_numbers[c] = _vertices.size()
		_vertices.append(Vector3(at.x, _height(at) if exact else _coarse(at), at.y))
		_exact.append(int(exact))
		return _numbers[c]


static func _near_wet(wet: PackedByteArray, columns: int, rows: int, i: int, j: int, margin: int) -> bool:
	for y: int in range(maxi(j - margin, 0), mini(j + margin + 1, rows)):
		for x: int in range(maxi(i - margin, 0), mini(i + margin + 1, columns)):
			if wet[y * columns + x] == 1:
				return true
	return false
