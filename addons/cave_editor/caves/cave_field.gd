class_name CaveField
extends RefCounted
## A CaveRock's rock sampled on a grid: for each point, roughly how far it is from the rock's
## surface, positive in rock and negative in air. The baker meshes it (SurfaceNets) and
## checks its walls (CaveWallCheck).
##
## The rock starts as flat ground (rock below y = 0, sky above). Then each shape, in tree
## order, carves air out of it (smooth minimum) or with `fill` adds rock back (smooth
## maximum), so a fill after a carve puts rock back into it. Ruin stairs do both: rock
## under themselves, then air above (RuinPiece.solid_distance).

## Floors meet walls with a fillet this wide, in metres.
const FLOOR_BLEND: float = 0.4
## How far under the ground's lowest point a grid with a ground reaches (whole_grid): rock
## under the ground there for the dark skin (CaveBaker.DARK_DEPTH) and the wall check.
const GROUND_DEPTH: float = 3.0
## The noise changes this much faster going up than across, so rock looks a little layered.
const STRATA: float = 1.6
## Granite's slabs are this many times the rock's noise wavelength across.
const GRANITE_SCALE: float = 1.5
## Granite's cell values spread evenly over -1..1, where the fractal noise mostly stays
## within half that: scaled down, its walls stray from the shapes about as far.
const GRANITE_AMPLITUDE: float = 0.5
## SHARP rock keeps this much of the noise: just enough that flat faces are not dead flat.
const SHARP_AMPLITUDE: float = 0.06

## Cave-space position of grid point (0, 0, 0), the spacing, and the number of points.
var origin: Vector3
## For a part of a cave's grid (sample_part): the whole grid's origin and where this
## part's point (0, 0, 0) is in it. A whole grid: its own origin and zero.
var grid_origin: Vector3
var offset := Vector3i.ZERO
var cell: float
var size: Vector3i
var values := PackedFloat32Array()
## Cave-space points in air the sky does not reach that count as open all the same: where
## a cave with no way in of its own is entered (from another cave; CaveRock.starts()).
## Air reached from them is a space of its own, apart from the sky's: sky_distance()
## counts it from START_DISTANCE, so the rock between it and the sky is still checked.
var starts := PackedVector3Array()
const START_DISTANCE: int = 1 << 20


## Samples the rock of the given shapes ([[shape, transform in cave space], ...]).
## The noise is scaled by amplitude (noise_amplitude() for the rock's style).
static func sample(shapes: Array, cell_size: float, noise: FastNoiseLite, amplitude: float = 1.0) -> CaveField:
	var grid: Array = whole_grid(shapes, cell_size)
	return sample_part(shapes, cell_size, noise, amplitude, grid[0], Vector3i.ZERO, grid[1], false)


## The grid a cave's shapes are sampled on (and prepares them): [the cave-space position
## of grid point (0, 0, 0), the number of points]. Points lie on multiples of the cell
## size, so moving one shape does not shift the whole grid, and a part of the grid
## sampled on its own (sample_part) has the same values as the whole.
##
## ground: the ground's height at (x, z) in cave space (a cave placed in a hillside,
## CaveRock.ground); empty for flat ground at y = 0. The grid then reaches over it.
## reach: x, z the grid reaches out to at least (CaveRock.ground_rect).
static func whole_grid(shapes: Array, cell_size: float, ground: Callable = Callable(), reach: Rect2 = Rect2()) -> Array:
	var region := AABB(Vector3(-cell_size, -cell_size, -cell_size), Vector3.ONE * cell_size * 2.0)
	for entry: Array in shapes:
		var shape: Object = entry[0]  # a shape node, or a CaveWalk.Stamp
		shape.prepare(entry[1])
		var margin: float = CaveForm.margin_of(shape) + 2.0 * cell_size
		region = region.merge(shape.bounds(entry[1]).grow(margin))
	if reach.has_area():
		region = region.merge(AABB(Vector3(reach.position.x, region.position.y, reach.position.y),
				Vector3(reach.size.x, region.size.y, reach.size.y)))
	if ground.is_valid():
		# Up over the ground's highest point and down under its lowest (a cave on a ridge
		# has ground falling away below its shapes), so the ground is in the grid everywhere.
		var top: float = region.end.y
		var bottom: float = region.position.y
		for x: float in range(int(floor(region.position.x)), int(ceil(region.end.x)) + 1, 2):
			for z: float in range(int(floor(region.position.z)), int(ceil(region.end.z)) + 1, 2):
				var h: float = ground.call(x, z)
				top = maxf(top, h)
				bottom = minf(bottom, h)
		var low_y: float = minf(region.position.y, bottom - GROUND_DEPTH)
		region = AABB(Vector3(region.position.x, low_y, region.position.z),
				Vector3(region.size.x, top + 2.0 * cell_size - low_y, region.size.z))
	var low: Vector3 = (region.position / cell_size).floor() * cell_size
	var high: Vector3 = (region.end / cell_size).ceil() * cell_size
	return [low, Vector3i(((high - low) / cell_size).round()) + Vector3i.ONE]


## Samples `size` grid points of the whole grid (whole_grid's origin `grid_low`) from its
## point `offset`, with the shapes in tree order; only the shapes whose box reaches the
## part are read. Every position is worked out from the whole grid's origin and indices,
## so a part has exactly the values the whole has there. prepare: prepare the shapes
## first (whole_grid does it).
static func sample_part(shapes: Array, cell_size: float, noise: FastNoiseLite, amplitude: float, grid_low: Vector3,
		offset: Vector3i, size: Vector3i, prepare: bool = true, ground: Callable = Callable()) -> CaveField:
	var field := CaveField.new()
	field.cell = cell_size
	field.grid_origin = grid_low
	field.offset = offset
	field.origin = grid_low + Vector3(offset) * cell_size
	field.size = size
	if prepare:
		for entry: Array in shapes:
			(entry[0] as Object).prepare(entry[1])
	var count: int = field.size.x * field.size.y * field.size.z
	field.values.resize(count)
	# The ground first: rock below it, sky above (flat at y = 0 without a ground).
	var heights := PackedFloat32Array()
	if ground.is_valid():
		heights.resize(field.size.x * field.size.z)
		for k: int in field.size.z:
			for i: int in field.size.x:
				var at: Vector3 = grid_low + Vector3(offset + Vector3i(i, 0, k)) * cell_size
				heights[i + field.size.x * k] = ground.call(at.x, at.z)
	for k: int in field.size.z:
		for j: int in field.size.y:
			var y: float = grid_low.y + (offset.y + j) * cell_size
			var row: int = field.size.x * (j + field.size.y * k)
			for i: int in field.size.x:
				field.values[row + i] = (heights[i + field.size.x * k] - y) if ground.is_valid() else -y

	for entry: Array in shapes:
		var shape: Object = entry[0]  # a shape node, or a CaveWalk.Stamp
		var margin: float = CaveForm.margin_of(shape) + cell_size
		var box: AABB = shape.bounds(entry[1]).grow(margin)
		var from: Vector3i = field.point_at(box.position).max(Vector3i.ZERO)
		var to: Vector3i = (field.point_at(box.end) + Vector3i.ONE).min(field.size - Vector3i.ONE)
		if from.x > to.x or from.y > to.y or from.z > to.z:
			continue  # does not reach this part
		var fill: bool = shape.fill
		var blend: float = CaveForm.blend_of(shape)
		# A ruin's stairs also put rock under themselves, before carving round them.
		var solid: bool = shape.has_method("has_solid") and shape.has_solid()
		for k: int in range(from.z, to.z + 1):
			for j: int in range(from.y, to.y + 1):
				for i: int in range(from.x, to.x + 1):
					var p: Vector3 = grid_low + Vector3(offset + Vector3i(i, j, k)) * cell_size
					var d: float = shape.distance(p, amplitude * noise.get_noise_3d(p.x, p.y * STRATA, p.z))
					var index: int = field.index(i, j, k)
					if solid:
						field.values[index] = maxf(field.values[index], -shape.solid_distance(p))
					if fill:
						field.values[index] = smooth_max(field.values[index], -d, blend)
					else:
						field.values[index] = smooth_min(field.values[index], d, blend)
	return field


## Steps through the air from the top of the grid to each air point, -1 for rock and for
## air the sky does not reach. Air the sky does not reach but a start does counts from
## START_DISTANCE there.
func sky_distance() -> PackedInt32Array:
	var distance := PackedInt32Array()
	distance.resize(values.size())
	distance.fill(-1)
	var queue := PackedInt32Array()
	var top: int = size.y - 1
	for k: int in size.z:
		for i: int in size.x:
			var at: int = index(i, top, k)
			if values[at] <= 0.0:
				distance[at] = 0
				queue.append(at)
	_spread(distance, queue)
	queue.clear()
	for at: int in start_points():
		if distance[at] < 0:
			distance[at] = START_DISTANCE
			queue.append(at)
	_spread(distance, queue)
	return distance


## The air grid point at each start (the nearest above or below it within a metre), if
## any.
func start_points() -> PackedInt32Array:
	var found := PackedInt32Array()
	for p: Vector3 in starts:
		var g: Vector3i = point_at(p)
		if g.x < 0 or g.z < 0 or g.x >= size.x or g.z >= size.z:
			continue
		for dj: int in [0, 1, -1, 2, -2]:
			var j: int = g.y + dj
			if j >= 0 and j < size.y and values[index(g.x, j, g.z)] <= 0.0:
				found.append(index(g.x, j, g.z))
				break
	return found


## Carries distances through the air from the queued points, a step a neighbour.
func _spread(distance: PackedInt32Array, queue: PackedInt32Array) -> void:
	var stride_y: int = size.x
	var stride_z: int = size.x * size.y
	var head: int = 0
	while head < queue.size():
		var at: int = queue[head]
		head += 1
		var i: int = at % size.x
		var j: int = (at / stride_y) % size.y
		var k: int = at / stride_z
		var next: int = distance[at] + 1
		for neighbour: int in [
				at - 1 if i > 0 else -1, at + 1 if i < size.x - 1 else -1,
				at - stride_y if j > 0 else -1, at + stride_y if j < size.y - 1 else -1,
				at - stride_z if k > 0 else -1, at + stride_z if k < size.z - 1 else -1]:
			if neighbour >= 0 and distance[neighbour] < 0 and values[neighbour] <= 0.0:
				distance[neighbour] = next
				queue.append(neighbour)


## Turns pockets of air the sky (or a start) cannot reach and smaller than max_volume (cubic metres)
## into rock: the noise leaves small bubbles inside the rock, which nobody can see but
## which make paper-thin walls. Sealed rooms bigger than that stay. Returns how many.
func fill_pockets(max_volume: float) -> int:
	var sky: PackedInt32Array = sky_distance()
	var seen := PackedByteArray()
	seen.resize(values.size())
	var max_points: int = ceili(max_volume / (cell * cell * cell))
	var filled: int = 0
	for start: int in values.size():
		if values[start] > 0.0 or sky[start] >= 0 or seen[start] == 1:
			continue
		# Flood the pocket.
		var pocket := PackedInt32Array([start])
		seen[start] = 1
		var head: int = 0
		while head < pocket.size():
			var at: int = pocket[head]
			head += 1
			var i: int = at % size.x
			var j: int = (at / size.x) % size.y
			var k: int = at / (size.x * size.y)
			for next: int in [
					at - 1 if i > 0 else -1, at + 1 if i < size.x - 1 else -1,
					at - size.x if j > 0 else -1, at + size.x if j < size.y - 1 else -1,
					at - size.x * size.y if k > 0 else -1, at + size.x * size.y if k < size.z - 1 else -1]:
				if next >= 0 and seen[next] == 0 and values[next] <= 0.0:
					seen[next] = 1
					pocket.append(next)
		if pocket.size() <= max_points:
			for at: int in pocket:
				values[at] = cell * 0.5
			filled += 1
	return filled


## The same for a part of a cave's grid (a cell bake's cube, CaveCellBaker), which cannot
## know what the sky reaches: fills the air pieces of up to max_volume that touch none of
## the grid's faces. A pocket lying in two neighbouring parts' grids (they overlap) is
## filled in both, so they agree; only a pocket longer than the overlap could differ.
## Returns how many were filled.
func fill_pockets_inside(max_volume: float) -> int:
	var seen := PackedByteArray()
	seen.resize(values.size())
	var max_points: int = ceili(max_volume / (cell * cell * cell))
	var filled: int = 0
	for start: int in values.size():
		if values[start] > 0.0 or seen[start] == 1:
			continue
		var pocket := PackedInt32Array([start])
		seen[start] = 1
		var head: int = 0
		var open: bool = false
		while head < pocket.size():
			var at: int = pocket[head]
			head += 1
			var i: int = at % size.x
			var j: int = (at / size.x) % size.y
			var k: int = at / (size.x * size.y)
			if i == 0 or j == 0 or k == 0 or i == size.x - 1 or j == size.y - 1 or k == size.z - 1:
				open = true
			for next: int in [
					at - 1 if i > 0 else -1, at + 1 if i < size.x - 1 else -1,
					at - size.x if j > 0 else -1, at + size.x if j < size.y - 1 else -1,
					at - size.x * size.y if k > 0 else -1, at + size.x * size.y if k < size.z - 1 else -1]:
				if next >= 0 and seen[next] == 0 and values[next] <= 0.0:
					seen[next] = 1
					pocket.append(next)
		if not open and pocket.size() <= max_points:
			for at: int in pocket:
				values[at] = cell * 0.5
			filled += 1
	return filled


## Pieces cut off from the rest: air neither the sky nor a start reaches (sealed rooms, after
## fill_pockets) and rock not joined to the rock at the grid's bottom (blobs hanging in
## the air; a thread of rock one grid point thick still joins). Returns {sealed_air,
## floating_rock}: each a list of pieces, {volume (cubic metres), at (a point in it)},
## largest first.
func islands() -> Dictionary:
	return {"sealed_air": _cut_off(true), "floating_rock": _cut_off(false)}


func _cut_off(air: bool) -> Array[Dictionary]:
	var label := PackedByteArray()
	label.resize(values.size())
	# Everything joined to the top (air) or the bottom (rock) of the grid first.
	var layer: int = size.y - 1 if air else 0
	var touching := PackedInt32Array()
	for k: int in size.z:
		for i: int in size.x:
			var at: int = index(i, layer, k)
			if (values[at] <= 0.0) == air:
				label[at] = 1
				touching.append(at)
	if air:  # a cave entered at a start is not cut off
		for at: int in start_points():
			if label[at] == 0:
				label[at] = 1
				touching.append(at)
	_flood(touching, label, air)
	var pieces: Array[Dictionary] = []
	for start: int in values.size():
		if label[start] == 0 and (values[start] <= 0.0) == air:
			label[start] = 1
			var points: int = _flood(PackedInt32Array([start]), label, air)
			var i: int = start % size.x
			var j: int = (start / size.x) % size.y
			var k: int = start / (size.x * size.y)
			pieces.append({"volume": points * cell * cell * cell, "at": position_of(i, j, k)})
	pieces.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["volume"] > b["volume"])
	return pieces


## Marks everything joined to queue's points (already marked) that is air (or rock, with
## air false). Returns how many points that is, the starts included.
func _flood(queue: PackedInt32Array, label: PackedByteArray, air: bool) -> int:
	var head: int = 0
	while head < queue.size():
		var at: int = queue[head]
		head += 1
		var i: int = at % size.x
		var j: int = (at / size.x) % size.y
		var k: int = at / (size.x * size.y)
		for next: int in [
				at - 1 if i > 0 else -1, at + 1 if i < size.x - 1 else -1,
				at - size.x if j > 0 else -1, at + size.x if j < size.y - 1 else -1,
				at - size.x * size.y if k > 0 else -1, at + size.x * size.y if k < size.z - 1 else -1]:
			if next >= 0 and label[next] == 0 and (values[next] <= 0.0) == air:
				label[next] = 1
				queue.append(next)
	return queue.size()


func index(i: int, j: int, k: int) -> int:
	return i + size.x * (j + size.y * k)


## The grid point at or below a cave-space position.
func point_at(p: Vector3) -> Vector3i:
	return Vector3i(((p - origin) / cell).floor())


func position_of(i: int, j: int, k: int) -> Vector3:
	return origin + Vector3(i, j, k) * cell


## Cave-space box the grid covers.
func region() -> AABB:
	return AABB(origin, Vector3(size - Vector3i.ONE) * cell)


## The field at a cave-space point, between grid points (trilinear): above 0 rock, below
## air. Outside the grid, rock under y = 0 and air above, as the field starts.
func value_at(p: Vector3) -> float:
	var g: Vector3 = (p - origin) / cell
	var low := Vector3i(g.floor())
	if low.x < 0 or low.y < 0 or low.z < 0 or low.x >= size.x - 1 or low.y >= size.y - 1 or low.z >= size.z - 1:
		return -p.y
	var t: Vector3 = g - Vector3(low)
	var c: Array[float] = []
	for n: int in 8:
		c.append(values[index(low.x + (n & 1), low.y + ((n >> 1) & 1), low.z + ((n >> 2) & 1))])
	var x00: float = lerpf(c[0], c[1], t.x)
	var x10: float = lerpf(c[2], c[3], t.x)
	var x01: float = lerpf(c[4], c[5], t.x)
	var x11: float = lerpf(c[6], c[7], t.x)
	return lerpf(lerpf(x00, x10, t.y), lerpf(x01, x11, t.y), t.z)


## Going down from p (in air) at most depth metres, the height where rock starts: the
## floor under p. NAN if p is in rock or there is no floor that near.
func floor_under(p: Vector3, depth: float) -> float:
	var above: float = value_at(p)
	if above >= 0.0:
		return NAN
	var step: float = cell * 0.25
	var y: float = p.y
	while y > p.y - depth:
		var below: float = value_at(Vector3(p.x, y - step, p.z))
		if below >= 0.0:
			return y - step * above / (above - below)
		above = below
		y -= step
	return NAN


## Polynomial smooth minimum: like minf, but rounded over a band of width k.
static func smooth_min(a: float, b: float, k: float) -> float:
	if k <= 0.0:
		return minf(a, b)
	var h: float = maxf(k - absf(a - b), 0.0) / k
	return minf(a, b) - h * h * k * 0.25


static func smooth_max(a: float, b: float, k: float) -> float:
	return -smooth_min(-a, -b, k)


## How much of the noise a style's shapes take.
static func noise_amplitude(style: int) -> float:
	if style == CaveRock.Style.SHARP:
		return SHARP_AMPLITUDE
	return GRANITE_AMPLITUDE if style == CaveRock.Style.GRANITE else 1.0


## The noise every shape of a CaveRock shares: -1..1, features about wavelength metres.
## GRANITE (CaveRock.Style): one value per Voronoi cell, so each cell's piece of wall is
## the smooth shape moved in or out by a constant, and cells meet in sharp steps along
## flat planes. The vertical squash (STRATA) makes the cells slabs.
static func make_noise(seed_value: int, wavelength: float, style: int = 0) -> FastNoiseLite:
	var noise := FastNoiseLite.new()
	noise.seed = seed_value
	if style == CaveRock.Style.GRANITE:
		noise.noise_type = FastNoiseLite.TYPE_CELLULAR
		noise.cellular_return_type = FastNoiseLite.RETURN_CELL_VALUE
		noise.cellular_jitter = 0.9
		noise.fractal_type = FastNoiseLite.FRACTAL_NONE
		noise.frequency = 1.0 / (wavelength * GRANITE_SCALE)
		return noise
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 1.0 / wavelength
	noise.fractal_octaves = 4
	return noise


## An editor-only see-through mesh child showing a shape (not saved with the scene).
static func make_preview(shape: Node3D) -> MeshInstance3D:
	var preview := MeshInstance3D.new()
	preview.name = "Preview"
	preview.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	preview.add_to_group(&"cave_shape_previews")
	shape.add_child(preview, false, Node.INTERNAL_MODE_FRONT)
	return preview


static func preview_material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.no_depth_test = false
	return material
