class_name CaveTerrain
extends RefCounted
## The ground of a terrain round a cave that stands in a level (CaveRock.terrain), for its bake: how high it is
## at every point of the cave's grid, where the cave comes out through it, and which part of the cave's own ground is kept.
##
## A cave baked by itself brings flat ground along. In a terrain its rock starts from the terrain's ground
## instead, so a passage that breaks the surface opens there. The terrain goes on being the ground: the cave keeps
## only a patch of its own round each opening (PATCH), a little under the terrain (SUNK), to show in the hole that is
## cut in the terrain there. Where to cut it (HOLE past the opening, and where the cave's ground sags by it) is kept with the bake: as lines the editor
## shows, and for a terrain made by a script (CaveRock.leaves_out).
##
## What a terrain's height is read from, the first of these it has:
##   get_height(at)        a method of its own: a place in the world, gives the height there (NAN: none)
##   data.get_height(at)   the same on its `data` (Terrain3D)
##   the meshes under it   MeshInstance3D, as they are drawn; caves are left out
##   its collision         what a ray from above hits
## Where it has none (a hole already cut, or past its edge) the ground is drawn on from what is round it.

## The cave's own ground lies so far under the terrain, in metres, or the two would flicker.
const SUNK: float = 0.05
## Its own ground is kept so far round an opening, in metres.
const PATCH: float = 6.0
## The hole to cut reaches so far past the opening.
const HOLE: float = 1.0
## Ground is read so far past the shapes: PATCH, and as far as the links reach (links()).
const MARGIN: float = 10.0
## Rays from above start so high over the cave's top node and end so far under it.
const RAY: float = 2000.0
## Openings smaller than this are none (square metres).
const LEAST: float = 1.0
## A link from the terrain's navmesh to the patch's stands so far to either side of the patch's edge.
const LINK: float = 1.5
## Ways a link is tried from the middle of an opening.
const LINK_WAYS: int = 8

## The grid (in the cave's space, x and z): its lowest corner, how many points, how far apart.
var low := Vector2.ZERO
var size := Vector2i.ZERO
var step: float = 0.5
## The ground's height at each point, SUNK already.
var heights := PackedFloat32Array()
## Each opening's points (indices of the grid), filled by find_mouths.
var mouths: Array[PackedInt32Array] = []
## Per point: does a shape change the ground there (1), or lower it (2)? How far is the next opening (metres, INF if further than PATCH + 1)?
var touched := PackedByteArray()
var off := PackedFloat32Array()


## The ground of `terrain` under and round a cave with these shapes that stands at `place`, or null if there is none there.
static func under(terrain: Node3D, place: Transform3D, shapes: Array, cell: float) -> CaveTerrain:
	var grid: Array = CaveField.whole_grid(shapes, cell)
	var from: Vector3 = grid[0]
	var past: float = ceilf(MARGIN / cell) * cell
	var made := CaveTerrain.new()
	made.step = cell
	made.low = Vector2(from.x, from.z) - Vector2.ONE * past
	made.size = Vector2i(grid[1].x, grid[1].z) + Vector2i.ONE * roundi(2.0 * past / cell)
	made.heights = _read(terrain, place, made.low, made.size, cell)
	if not fill_gaps(made.heights, made.size):
		return null
	for n: int in made.heights.size():
		made.heights[n] -= SUNK
	return made


## The part of the ground it covers (CaveRock.ground_rect).
func rect() -> Rect2:
	return Rect2(low, Vector2(size - Vector2i.ONE) * step)


## The ground's height at (x, z) in the cave's space (CaveRock.ground).
func height(x: float, z: float) -> float:
	return _between(heights, x, z)


func _between(values: PackedFloat32Array, x: float, z: float) -> float:
	var at := Vector2((x - low.x) / step, (z - low.y) / step).clamp(Vector2.ZERO, Vector2(size - Vector2i.ONE))
	var i: int = mini(int(at.x), size.x - 2)
	var k: int = mini(int(at.y), size.y - 2)
	var n: int = i + size.x * k
	return lerpf(lerpf(values[n], values[n + 1], at.x - i), lerpf(values[n + size.x], values[n + size.x + 1], at.x - i), at.y - k)


## Points nothing was read for (NAN) get the height of the ground round them, smoothed. False if nothing was read at all.
static func fill_gaps(of: PackedFloat32Array, wide: Vector2i) -> bool:
	var gaps := PackedInt32Array()
	for n: int in of.size():
		if is_nan(of[n]):
			gaps.append(n)
	if gaps.size() == of.size():
		return false
	var open: PackedInt32Array = gaps
	while not open.is_empty():  # inwards, a ring at a time
		var left := PackedInt32Array()
		var ring: Dictionary[int, float] = {}
		for n: int in open:
			var mean: float = _mean_round(of, n, wide)
			if is_nan(mean):
				left.append(n)
			else:
				ring[n] = mean
		for n: int in ring:
			of[n] = ring[n]
		open = left
	for k: int in 40:
		for n: int in gaps:
			of[n] = _mean_round(of, n, wide)
	return true


static func _mean_round(of: PackedFloat32Array, n: int, wide: Vector2i) -> float:
	var sum: float = 0.0
	var count: int = 0
	var i: int = n % wide.x
	for next: int in [n - 1 if i > 0 else -1, n + 1 if i < wide.x - 1 else -1, n - wide.x, n + wide.x]:
		if next >= 0 and next < of.size() and not is_nan(of[next]):
			sum += of[next]
			count += 1
	return sum / count if count > 0 else NAN


static func _read(terrain: Node3D, place: Transform3D, from: Vector2, wide: Vector2i, cell: float) -> PackedFloat32Array:
	var found := PackedFloat32Array()
	found.resize(wide.x * wide.y)
	found.fill(NAN)
	var asked: Object = _teller(terrain)
	if asked != null:
		for n: int in found.size():
			var at: Vector3 = place * Vector3(from.x + (n % wide.x) * cell, 0.0, from.y + floori(float(n) / wide.x) * cell)
			var told: Variant = asked.call(&"get_height", at)
			if (told is float or told is int) and is_finite(told):
				found[n] = (told as float) - place.origin.y
		return found
	if _read_meshes(terrain, place, from, wide, cell, found):
		return found
	_read_collision(terrain, place, from, wide, cell, found)
	return found


## Who tells the terrain's height at a place: the node itself, its `data`, or nobody (null).
static func _teller(terrain: Node3D) -> Object:
	for one: Variant in [terrain, terrain.get(&"data")]:
		if one is Object and is_instance_valid(one) and (one as Object).has_method(&"get_height"):
			for method: Dictionary in (one as Object).get_method_list():
				if method["name"] == "get_height" and (method["args"] as Array).size() == 1 and method["args"][0]["type"] in [TYPE_VECTOR3, TYPE_NIL]:
					return one
	return null


static func _is_caves(node: Node, terrain: Node) -> bool:
	var above: Node = node
	while above != null and above != terrain:
		if above is CaveRock:
			return true
		above = above.get_parent()
	return false


static func _read_meshes(terrain: Node3D, place: Transform3D, from: Vector2, wide: Vector2i, cell: float, found: PackedFloat32Array) -> bool:
	var drawn: Array[Node] = terrain.find_children("*", "MeshInstance3D", true, false)
	if terrain is MeshInstance3D:
		drawn.append(terrain)
	var to_cave: Transform3D = place.affine_inverse()
	var any: bool = false
	for node: Node in drawn:
		var mesh: Mesh = (node as MeshInstance3D).mesh
		if mesh == null or _is_caves(node, terrain):
			continue
		var there: Transform3D = to_cave * (node as MeshInstance3D).global_transform
		var box: AABB = there * mesh.get_aabb()
		var a := Vector2i(((Vector2(box.position.x, box.position.z) - from) / cell).floor()).clamp(Vector2i.ZERO, wide)
		var b := (Vector2i(((Vector2(box.end.x, box.end.z) - from) / cell).ceil()) + Vector2i.ONE).clamp(Vector2i.ZERO, wide)
		if a.x >= b.x or a.y >= b.y:
			continue
		var faces: TriangleMesh = mesh.generate_triangle_mesh()
		if faces == null:
			continue
		var back: Transform3D = there.affine_inverse()
		var down: Vector3 = (back.basis * Vector3.DOWN).normalized()
		for k: int in range(a.y, b.y):
			for i: int in range(a.x, b.x):
				var hit: Dictionary = faces.intersect_ray(back * Vector3(from.x + i * cell, box.end.y + 1.0, from.y + k * cell), down)
				if hit.is_empty():
					continue
				any = true
				var n: int = i + wide.x * k
				var high: float = (there * (hit["position"] as Vector3)).y
				found[n] = high if is_nan(found[n]) else maxf(found[n], high)
	return any


static func _read_collision(terrain: Node3D, place: Transform3D, from: Vector2, wide: Vector2i, cell: float, found: PackedFloat32Array) -> void:
	var space: PhysicsDirectSpaceState3D = terrain.get_world_3d().direct_space_state
	for n: int in found.size():
		var top: Vector3 = place * Vector3(from.x + (n % wide.x) * cell, RAY, from.y + floori(float(n) / wide.x) * cell)
		var ray := PhysicsRayQueryParameters3D.create(top, top + Vector3.DOWN * 2.0 * RAY)
		for tries: int in 16:  # through what stands on it
			var hit: Dictionary = space.intersect_ray(ray)
			if hit.is_empty():
				break
			var body := hit["collider"] as Node
			if body != null and (body == terrain or terrain.is_ancestor_of(body)) and not _is_caves(body, terrain):
				found[n] = (hit["position"] as Vector3).y - place.origin.y
				break
			ray.exclude = ray.exclude + [hit["rid"]]


## Finds where the shapes (already prepared) come out through the ground: `mouths`, `touched` and `off`.
func find_mouths(shapes: Array, noise: FastNoiseLite, amplitude: float) -> void:
	touched.resize(heights.size())
	touched.fill(0)
	off.resize(heights.size())
	off.fill(INF)
	mouths.clear()
	# Only the points some shape's box comes near.
	var near := PackedByteArray()
	near.resize(heights.size())
	for entry: Array in shapes:
		var box: AABB = (entry[0].bounds(entry[1]) as AABB).grow(CaveForm.margin_of(entry[0]) + step)
		var a: Vector2i = _point(box.position).clamp(Vector2i.ZERO, size - Vector2i.ONE)
		var b: Vector2i = (_point(box.end) + Vector2i.ONE).clamp(Vector2i.ZERO, size - Vector2i.ONE)
		for k: int in range(a.y, b.y + 1):
			for i: int in range(a.x, b.x + 1):
				var ground: float = heights[i + size.x * k]
				if box.position.y < ground + 2.0 and box.end.y > ground - 2.0:
					near[i + size.x * k] = 1
	var open := PackedByteArray()
	open.resize(heights.size())
	for n: int in heights.size():
		if near[n] == 0:
			continue
		var at := Vector3(low.x + (n % size.x) * step, heights[n], low.y + floori(float(n) / size.x) * step)
		var steep: float = 1.0 + _slope(n)
		for up: float in [-0.3, 0.3, -1.0, 1.0]:
			var value: float = _value(shapes, at + Vector3.UP * up * steep, at.y, noise, amplitude)
			if up == -0.3 and value < 0.0:
				open[n] = 1
			var more: float = value + up * steep  # rock than the ground alone has
			if absf(more) > 0.05:
				touched[n] = maxi(touched[n], 2 if more < 0.0 else 1)
	for n: int in open.size():
		if open[n] != 1:
			continue
		var group := PackedInt32Array([n])
		open[n] = 2
		var next: int = 0
		while next < group.size():
			var i: int = group[next] % size.x
			var k: int = floori(float(group[next]) / size.x)
			next += 1
			for z: int in range(maxi(k - 1, 0), mini(k + 2, size.y)):
				for x: int in range(maxi(i - 1, 0), mini(i + 2, size.x)):
					if open[x + size.x * z] == 1:
						open[x + size.x * z] = 2
						group.append(x + size.x * z)
		if group.size() * step * step >= LEAST:
			mouths.append(group)
	var reach: int = ceili((PATCH + 1.0) / step)
	for group: PackedInt32Array in mouths:
		for n: int in group:
			var i: int = n % size.x
			var k: int = floori(float(n) / size.x)
			off[n] = 0.0
			if i > 0 and k > 0 and i < size.x - 1 and k < size.y - 1 and open[n - 1] == 2 and open[n + 1] == 2 and open[n - size.x] == 2 and open[n + size.x] == 2:
				continue  # inside it: its rim is nearer to all else
			for z: int in range(maxi(k - reach, 0), mini(k + reach + 1, size.y)):
				for x: int in range(maxi(i - reach, 0), mini(i + reach + 1, size.x)):
					var m: int = x + size.x * z
					off[m] = minf(off[m], Vector3((x - i) * step, heights[m] - heights[n], (z - k) * step).length())


func _point(at: Vector3) -> Vector2i:
	return Vector2i(((Vector2(at.x, at.z) - low) / step).floor())


## How steep the ground is at a point: metres up for each across.
func _slope(n: int) -> float:
	var i: int = clampi(n % size.x, 1, size.x - 2)
	var k: int = clampi(floori(float(n) / size.x), 1, size.y - 2)
	var m: int = i + size.x * k
	return Vector2(heights[m + 1] - heights[m - 1], heights[m + size.x] - heights[m - size.x]).length() / (2.0 * step)


## The rock at a place as CaveField samples it, over ground so high.
static func _value(shapes: Array, p: Vector3, ground: float, noise: FastNoiseLite, amplitude: float) -> float:
	var value: float = ground - p.y
	var rough: float = amplitude * noise.get_noise_3d(p.x, p.y * CaveField.STRATA, p.z)
	for entry: Array in shapes:
		var shape: Object = entry[0]
		if shape.fill:
			value = CaveField.smooth_max(value, -(shape.distance(p, rough) as float), CaveForm.blend_of(shape))
		else:
			value = CaveField.smooth_min(value, shape.distance(p, rough), CaveForm.blend_of(shape))
	return value


## Takes the triangles out of a bake's surface that are nothing but the terrain's ground, away from the openings.
func drop_ground(surface: Dictionary) -> void:
	var vertices: PackedVector3Array = surface["vertices"]
	var plain := PackedByteArray()  # per vertex: ground that no shape has changed, further than PATCH from an opening
	plain.resize(vertices.size())
	for v: int in vertices.size():
		var at: Vector3 = vertices[v]
		var p: Vector2i = _point(at).clamp(Vector2i.ZERO, size - Vector2i(2, 2))
		var n: int = p.x + size.x * p.y
		if absf(at.y - height(at.x, at.z)) > step * (1.0 + _slope(n)):
			continue
		plain[v] = 1
		for m: int in [n, n + 1, n + size.x, n + size.x + 1]:
			if touched[m] != 0 or off[m] < PATCH:
				plain[v] = 0
				break
	var indices: PackedInt32Array = surface["indices"]
	var kept := PackedInt32Array()
	for t: int in range(0, indices.size(), 3):
		if plain[indices[t]] == 0 or plain[indices[t + 1]] == 0 or plain[indices[t + 2]] == 0:
			kept.append(indices[t])
			kept.append(indices[t + 1])
			kept.append(indices[t + 2])
	surface["indices"] = kept


## What a part of the bake is made of here, for its key: the ground's heights and openings, if the part reaches up to it.
func key_of(box: AABB) -> int:
	var a: Vector2i = _point(box.position).clamp(Vector2i.ZERO, size - Vector2i.ONE)
	var b: Vector2i = (_point(box.end) + Vector2i.ONE).clamp(Vector2i.ZERO, size - Vector2i.ONE)
	var parts: Array = []
	var reaches: bool = false
	for k: int in range(a.y, b.y + 1):
		var row: PackedFloat32Array = heights.slice(a.x + size.x * k, b.x + 1 + size.x * k)
		for high: float in row:
			reaches = reaches or high < box.end.y + 2.0
		parts.append([row, touched.slice(a.x + size.x * k, b.x + 1 + size.x * k), off.slice(a.x + size.x * k, b.x + 1 + size.x * k)])
	return hash(parts) if reaches else 1


## The lowest ground over a box.
func lowest(box: AABB) -> float:
	var a: Vector2i = _point(box.position).clamp(Vector2i.ZERO, size - Vector2i.ONE)
	var b: Vector2i = (_point(box.end) + Vector2i.ONE).clamp(Vector2i.ZERO, size - Vector2i.ONE)
	var found: float = INF
	for k: int in range(a.y, b.y + 1):
		for i: int in range(a.x, b.x + 1):
			found = minf(found, heights[i + size.x * k])
	return found


## Ways between the terrain's navmesh and the cave's over the edge of each patch: [from (on the patch), to (on the
## terrain)]. The two lie over each other and share no edge, so nobody would find in without them.
func links() -> Array[PackedVector3Array]:
	var found: Array[PackedVector3Array] = []
	var climbs: float = tan(deg_to_rad(40.0))
	for group: PackedInt32Array in mouths:
		var middle := Vector2.ZERO
		for n: int in group:
			middle += (low + Vector2(n % size.x, floori(float(n) / size.x)) * step) / group.size()
		for way: int in LINK_WAYS:
			var along := Vector2.from_angle(TAU * way / LINK_WAYS)
			var far: float = 0.0
			while far < 60.0 and _off_at(middle + along * far) < PATCH:
				far += step
			var ends := PackedVector3Array()
			for side: float in [-LINK, LINK]:
				var at: Vector2 = middle + along * (far + side)
				if not rect().grow(-step).has_point(at) or _touched_at(at) or (side < 0.0) == (_off_at(at) >= PATCH):
					break
				ends.append(Vector3(at.x, height(at.x, at.y) + (SUNK if side > 0.0 else 0.0), at.y))
			if ends.size() == 2 and absf(ends[1].y - ends[0].y) <= climbs * 2.0 * LINK:
				found.append(ends)
	return found


func _off_at(at: Vector2) -> float:
	var p := Vector2i(((at - low) / step).round()).clamp(Vector2i.ZERO, size - Vector2i.ONE)
	return off[p.x + size.x * p.y]


func _touched_at(at: Vector2) -> bool:
	var p := Vector2i(((at - low) / step).round()).clamp(Vector2i.ZERO, size - Vector2i.ONE)
	return touched[p.x + size.x * p.y] != 0


## What is kept of it with the bake (CaveCellIndex.stats, "terrain"): how many openings, their hole's edge as pairs of
## points on the terrain, and the hole itself by the grid's points.
func said() -> Dictionary:
	var hole := PackedByteArray()
	hole.resize(off.size())
	var past := PackedFloat32Array()  # how far a point is past the hole's edge, no more than a step
	past.resize(off.size())
	var lines := PackedVector3Array()
	for n: int in off.size():
		# Where the ground sags by an opening the terrain would stand over it with a step: there too, as far as the patch is sure to reach.
		past[n] = clampf(off[n] - HOLE, -step, step) if touched[n] != 2 or off[n] > PATCH - 1.0 else -step
		hole[n] = 1 if past[n] <= 0.0 else 0
	for k: int in size.y - 1:
		for i: int in size.x - 1:
			var n: int = i + size.x * k
			var cut: Array[Vector2] = []  # where the edge crosses this square's sides
			for side: Array in [[n, n + 1, Vector2(i, k), Vector2.RIGHT], [n + 1, n + size.x + 1, Vector2(i + 1, k), Vector2.DOWN],
					[n + size.x, n + size.x + 1, Vector2(i, k + 1), Vector2.RIGHT], [n, n + size.x, Vector2(i, k), Vector2.DOWN]]:
				var a: float = past[side[0]]
				var b: float = past[side[1]]
				if (a <= 0.0) != (b <= 0.0):
					cut.append((side[2] as Vector2) + (side[3] as Vector2) * (a / (a - b)))
			for pair: int in range(0, cut.size() - 1, 2):
				for at: Vector2 in [low + cut[pair] * step, low + cut[pair + 1] * step]:
					lines.append(Vector3(at.x, height(at.x, at.y) + SUNK, at.y))
	return {"openings": mouths.size(), "lines": lines, "hole": hole, "low": low, "size": size, "step": step}


## Is a place in the cave's space in the hole that `said` tells of?
static func in_hole(told: Dictionary, at: Vector3) -> bool:
	if told.is_empty():
		return false
	var wide: Vector2i = told["size"]
	var p := Vector2i(((Vector2(at.x, at.z) - (told["low"] as Vector2)) / (told["step"] as float)).round())
	return p.x >= 0 and p.y >= 0 and p.x < wide.x and p.y < wide.y and (told["hole"] as PackedByteArray)[p.x + wide.x * p.y] == 1
