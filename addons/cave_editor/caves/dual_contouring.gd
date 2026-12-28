class_name DualContouring
extends RefCounted
## Meshes a CaveField (CaveBaker, when a shape is crisp)
## like SurfaceNets (one vertex per cell the surface passes through, one quad per grid
## edge it crosses), but places each cell's vertex where the surface's planes meet
## (dual contouring): at each crossing on the cell's edges it takes the surface's normal
## from the shapes themselves, and puts the vertex at the point nearest all those planes
## (a least-squares fit, pulled a little toward the crossings' middle so flat faces stay
## put). A box corner lands on its corner instead of being cut off across the cell.
##
## Only in cells within a cell of a crisp shape's surface (CaveChamber.crisp, CaveForm.BUILT); everywhere
## else the vertex goes where SurfaceNets puts it, so with no crisp shape the mesh is
## SurfaceNets' and the two kinds of cell join without a seam (same cells, same quads).
## The result's "crisp" array marks the vertices placed the crisp way: 1, or 2 on what was built (CaveForm).
##
## The normals come from value(p): the same field the grid was sampled from, evaluated
## anywhere (CaveField sampling, without the grid). Slow: it re-evaluates the shapes
## near the cell, but only in crisp cells.

## Pull toward the crossings' middle, in cell units: keeps vertices on flat and
## gently curved surfaces where surface nets would put them.
const BIAS: float = 0.05
## Less for what was built (CaveForm), whose corners are to be where they were drawn.
const BUILT_BIAS: float = 0.01
## The field at a cell's corner is a plane's if it is no further from what that would make it (metres).
const UNSEEN: float = 0.03
const NORMAL_STEP: float = 0.02  # metres, for the central-difference normal
## Of a quad's two diagonals the one is better that is so much nearer to the shapes' surface (metres).
const ON_IT: float = 0.01
## A cell is crisp only if the field at its middle is within this many cells of the
## crisp shape's own value there (it is that shape's surface, not another's).
const OWN_SURFACE: float = 0.15
const MIN_AREA: float = 1e-8


## The field at a cave-space point from its shapes, as CaveField.sample combines them.
static func value(shapes: Array, p: Vector3, noise: FastNoiseLite, amplitude: float) -> float:
	var v: float = -p.y
	for entry: Array in shapes:
		var shape: Object = entry[0]
		var d: float = shape.distance(p, amplitude * noise.get_noise_3d(p.x, p.y * CaveField.STRATA, p.z))
		if shape.fill:
			v = CaveField.smooth_max(v, -d, CaveForm.blend_of(shape))
		else:
			v = CaveField.smooth_min(v, d, CaveForm.blend_of(shape))
	return v


## shapes as for CaveField.sample, already prepared (sample does that). Returns
## {vertices, normals, indices} like SurfaceNets.build.
static func build(field: CaveField, shapes: Array, noise: FastNoiseLite, amplitude: float) -> Dictionary:
	return build_owned(field, shapes, noise, amplitude, field.size, Vector3i.ZERO, field.size)


## The same for one part of a cave's grid, as SurfaceNets.build_owned: only the quads of
## the grid edges from own_lo up to (not including) own_hi, so parts sharing out the grid
## make the whole mesh between them.
static func build_owned(field: CaveField, shapes: Array, noise: FastNoiseLite, amplitude: float, whole_size: Vector3i,
		own_lo: Vector3i, own_hi: Vector3i) -> Dictionary:
	var size: Vector3i = field.size
	var part_at: Vector3i = field.offset
	var grid_origin: Vector3 = field.origin if part_at == Vector3i.ZERO else field.grid_origin
	var whole_cells: Vector3i = whole_size - Vector3i.ONE
	var cells := Vector3i(size.x - 1, size.y - 1, size.z - 1)
	var values: PackedFloat32Array = field.values
	var cell_vertex := PackedInt32Array()
	cell_vertex.resize(cells.x * cells.y * cells.z)
	cell_vertex.fill(-1)
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var crisp := PackedByteArray()
	var nears: Dictionary[int, Array] = {}  # the shapes near a vertex on what was built
	var corner_offsets := PackedInt32Array()
	for c: Vector3i in SurfaceNets.CORNERS:
		corner_offsets.append(c.x + size.x * (c.y + size.y * c.z))
	var corner := PackedFloat32Array()
	corner.resize(8)
	# Only the shapes near a cell matter for its normals.
	var boxes: Array[AABB] = []
	for entry: Array in shapes:
		var shape: Object = entry[0]
		boxes.append(shape.bounds(entry[1]).grow(CaveForm.margin_of(shape) + field.cell * 2.0))

	var cell_from: Vector3i = (own_lo - Vector3i.ONE - part_at).max(Vector3i.ZERO)
	var cell_to: Vector3i = (own_hi - part_at).min(cells)
	for k: int in range(cell_from.z, cell_to.z):
		for j: int in range(cell_from.y, cell_to.y):
			for i: int in range(cell_from.x, cell_to.x):
				var base: int = i + size.x * (j + size.y * k)
				var inside: bool = values[base] > 0.0
				var mixed: bool = false
				for c: int in 8:
					corner[c] = values[base + corner_offsets[c]]
					if (corner[c] > 0.0) != inside:
						mixed = true
				if not mixed:
					continue
				var g: Vector3i = part_at + Vector3i(i, j, k)
				var origin: Vector3 = grid_origin + Vector3(g) * field.cell
				var cell_box := AABB(origin, Vector3.ONE * field.cell)
				var near: Array = []
				var sharp: bool = false
				var middle: Vector3 = origin + Vector3.ONE * field.cell * 0.5
				var crisp_here: Array[Object] = []
				for s: int in shapes.size():
					if boxes[s].intersects(cell_box):
						near.append(shapes[s])
						var shape: Object = shapes[s][0]
						if shape.get("crisp") == true and absf(shape.distance(middle, 0.0)) <= field.cell:
							crisp_here.append(shape)
				# Crisp only where a crisp shape is the surface: where it meets rough rock, the
				# rough rock is (the field there is not the crisp shape's own), and its bumps
				# would pull the vertex into spikes.
				if not crisp_here.is_empty():
					var offset: float = amplitude * noise.get_noise_3d(middle.x, middle.y * CaveField.STRATA, middle.z)
					var here: float = value(near, middle, noise, amplitude)
					for shape: Object in crisp_here:
						var own: float = shape.distance(middle, offset)
						if absf(here - (-own if shape.fill else own)) <= OWN_SURFACE * field.cell:
							sharp = true
							break
				if not sharp:
					_add_smooth_vertex(field, corner, origin, vertices, normals)
					vertices[vertices.size() - 1] = _on_sides(vertices[vertices.size() - 1], grid_origin, field.cell, g.x, g.z, whole_cells)
					crisp.append(0)
					cell_vertex[i + cells.x * (j + cells.y * k)] = vertices.size() - 1
					continue
				# Hermite data: where the surface crosses each edge (cell units) and its normal.
				var points: Array[Vector3] = []
				var planes: Array[Vector3] = []
				var own: Array[bool] = []
				var mass := Vector3.ZERO
				for edge: Vector2i in SurfaceNets.EDGES:
					var a: float = corner[edge.x]
					var b: float = corner[edge.y]
					if (a > 0.0) == (b > 0.0):
						continue
					var t: float = a / (a - b)
					var local: Vector3 = Vector3(SurfaceNets.CORNERS[edge.x]).lerp(Vector3(SurfaceNets.CORNERS[edge.y]), t)
					var p: Vector3 = origin + local * field.cell
					var h: float = NORMAL_STEP
					var gradient := Vector3(
						value(near, p + Vector3(h, 0, 0), noise, amplitude) - value(near, p - Vector3(h, 0, 0), noise, amplitude),
						value(near, p + Vector3(0, h, 0), noise, amplitude) - value(near, p - Vector3(0, h, 0), noise, amplitude),
						value(near, p + Vector3(0, 0, h), noise, amplitude) - value(near, p - Vector3(0, 0, h), noise, amplitude))
					points.append(local)
					planes.append(gradient.normalized() if gradient.length_squared() > 1e-12 else Vector3.ZERO)
					# Only a crisp shape's own crossings shape the corner: where it meets rough
					# rock, the rough rock's bumps would pull the vertex into spikes.
					var crossing_offset: float = amplitude * noise.get_noise_3d(p.x, p.y * CaveField.STRATA, p.z)
					var owned: bool = false
					for shape: Object in crisp_here:
						owned = owned or absf(shape.distance(p, crossing_offset)) <= OWN_SURFACE * field.cell
					own.append(owned)
					mass += local
				mass /= points.size()
				var built: bool = crisp_here.any(func(shape: Object) -> bool: return CaveForm.of(shape) == CaveForm.Kind.BUILT)
				var average := Vector3.ZERO
				for normal: Vector3 in planes:
					average += normal
				var local_vertex: Vector3 = _nearest_to_planes(points, planes, own, mass, BUILT_BIAS if built else BIAS)
				if built:
					var seen: int = points.size()
					_find_unseen(near, crisp_here, corner, origin, field.cell, noise, amplitude, points, planes, own)
					var with_unseen: Vector3 = _nearest_to_planes(points, planes, own, mass, BUILT_BIAS) if points.size() > seen else local_vertex
					if with_unseen.distance_to(with_unseen.clamp(Vector3.ZERO, Vector3.ONE)) < 0.02 \
							and _is_on_planes(with_unseen, points, planes, own, UNSEEN * 1.5 / field.cell):
						local_vertex = with_unseen
				var in_cell: Vector3 = local_vertex.clamp(Vector3.ZERO, Vector3.ONE)
				# An edge may run through the corner of a cell beside this one that the surface seems to
				# miss, and which so has no vertex to put on it: then this one's goes there.
				if not built or not _is_free(values, size, corner_offsets, Vector3i(i, j, k) + Vector3i(local_vertex.floor()), Vector3i(i, j, k)):
					local_vertex = in_cell
				cell_vertex[i + cells.x * (j + cells.y * k)] = vertices.size()
				vertices.append(origin + local_vertex * field.cell)
				normals.append(-average.normalized() if average.length_squared() > 1e-12 else Vector3.UP)
				crisp.append(2 if built else 1)
				if built:
					nears[vertices.size() - 1] = near

	var indices := PackedInt32Array()
	for axis: int in 3:
		var step: Vector3i = SurfaceNets.AXES[axis]
		var u: Vector3i = SurfaceNets.AXES[(axis + 1) % 3]
		var v: Vector3i = SurfaceNets.AXES[(axis + 2) % 3]
		var step_offset: int = step.x + size.x * (step.y + size.y * step.z)
		var from: Vector3i = own_lo.max(u + v)
		var to: Vector3i = own_hi.min(whole_cells)
		for gk: int in range(from.z, to.z):
			for gj: int in range(from.y, to.y):
				for gi: int in range(from.x, to.x):
					var point := Vector3i(gi, gj, gk) - part_at
					var base: int = point.x + size.x * (point.y + size.y * point.z)
					var a: float = values[base]
					var b: float = values[base + step_offset]
					if (a > 0.0) == (b > 0.0):
						continue
					var c00: int = SurfaceNets._cell(cell_vertex, cells, point - u - v)
					var c10: int = SurfaceNets._cell(cell_vertex, cells, point - v)
					var c11: int = SurfaceNets._cell(cell_vertex, cells, point)
					var c01: int = SurfaceNets._cell(cell_vertex, cells, point - u)
					var quad := PackedInt32Array([c00, c11, c10, c00, c01, c11]) if a > 0.0 \
							else PackedInt32Array([c00, c10, c11, c00, c11, c01])
					# Split on the same diagonal as SurfaceNets, but where a crisp vertex folds
					# the quad over an edge running across the grid, on whichever diagonal
					# passes nearer where the surface crosses this grid edge: the other cuts
					# a tooth into the edge.
					if crisp[c00] > 0 or crisp[c10] > 0 or crisp[c11] > 0 or crisp[c01] > 0:
						var other := PackedInt32Array([c00, c01, c10, c01, c11, c10]) if a > 0.0 \
								else PackedInt32Array([c00, c10, c01, c10, c11, c01])
						var at: Vector3 = grid_origin + (Vector3(point + part_at) + Vector3(step) * (a / (a - b))) * field.cell
						# On what was built the one that lies on it: the other goes from a wall over to the floor,
						# through the air or the rock.
						var by: int = -1
						for c: int in [c00, c10, c11, c01]:
							by = c if crisp[c] == 2 else by
						var better: float = 0.0
						if by >= 0:
							better = absf(value(nears[by], (vertices[c00] + vertices[c11]) * 0.5, noise, amplitude)) \
									- absf(value(nears[by], (vertices[c10] + vertices[c01]) * 0.5, noise, amplitude))
						if better > ON_IT if absf(better) > ON_IT else _miss(vertices, other, at, Vector3(step) * field.cell) \
								< _miss(vertices, quad, at, Vector3(step) * field.cell):
							quad = other
					for t: int in [0, 3]:
						var p0: Vector3 = vertices[quad[t]]
						if (vertices[quad[t + 1]] - p0).cross(vertices[quad[t + 2]] - p0).length_squared() > MIN_AREA:
							indices.append_array(quad.slice(t, t + 3))
	return {"vertices": vertices, "normals": normals, "indices": indices, "crisp": crisp}


## The point (cell units) nearest to all the planes that are the crisp shapes' own, by least squares: the sum
## of (n . (x - p))^2, plus pull * |x - mass|^2.
static func _nearest_to_planes(points: Array[Vector3], planes: Array[Vector3], own: Array[bool], mass: Vector3, pull: float) -> Vector3:
	var ata := Basis(Vector3(pull, 0, 0), Vector3(0, pull, 0), Vector3(0, 0, pull))
	var atb := Vector3.ZERO
	for n: int in points.size():
		if not own[n]:
			continue
		var normal: Vector3 = planes[n]
		ata.x += normal * normal.x
		ata.y += normal * normal.y
		ata.z += normal * normal.z
		atb += normal * normal.dot(points[n] - mass)
	return mass + ata.inverse() * atb


## Is a point (cell units) on all the planes that are the crisp shapes' own, or no further off any than this?
static func _is_on_planes(at: Vector3, points: Array[Vector3], planes: Array[Vector3], own: Array[bool], off: float) -> bool:
	for n: int in points.size():
		if own[n] and absf(planes[n].dot(at - points[n])) > off:
			return false
	return true


## An edge can run through a cell without the surface crossing the cell's own edges on both sides of it.
## But the field at the cell's corners tells: where it is not what the planes seen make it, there is
## another plane, which this adds to them. For built shapes, whose field is a true distance.
static func _find_unseen(near: Array, built: Array[Object], corner: PackedFloat32Array, origin: Vector3, cell: float,
		noise: FastNoiseLite, amplitude: float, points: Array[Vector3], planes: Array[Vector3], own: Array[bool]) -> void:
	for c: int in 8:
		var local := Vector3(SurfaceNets.CORNERS[c])
		var known: bool = false
		for n: int in points.size():
			if absf(planes[n].dot(local - points[n]) * cell - corner[c]) < UNSEEN:
				known = true
				break
		if known:
			continue
		var p: Vector3 = origin + local * cell
		if not built.any(func(shape: Object) -> bool: return absf(absf(shape.distance(p, 0.0)) - absf(corner[c])) < 0.01):
			continue  # not a built shape's own there
		var h: float = NORMAL_STEP
		var gradient := Vector3(
			value(near, p + Vector3(h, 0, 0), noise, amplitude) - value(near, p - Vector3(h, 0, 0), noise, amplitude),
			value(near, p + Vector3(0, h, 0), noise, amplitude) - value(near, p - Vector3(0, h, 0), noise, amplitude),
			value(near, p + Vector3(0, 0, h), noise, amplitude) - value(near, p - Vector3(0, 0, h), noise, amplitude)) / (2.0 * h)
		if gradient.length() < 0.5:
			continue  # on a ridge of the field: no one plane's
		points.append(local - gradient * corner[c] / gradient.length_squared() / cell)
		planes.append(gradient.normalized())
		own.append(true)


## Is a cell within one of `from`, in the grid, and all rock or all air, so that no vertex of its own is in it?
static func _is_free(values: PackedFloat32Array, size: Vector3i, corners: PackedInt32Array, cell: Vector3i, from: Vector3i) -> bool:
	if cell == from or cell != cell.clamp(from - Vector3i.ONE, from + Vector3i.ONE) \
			or cell != cell.clamp(Vector3i.ZERO, size - Vector3i(2, 2, 2)):
		return false
	var base: int = cell.x + size.x * (cell.y + size.y * cell.z)
	for c: int in corners:
		if (values[base + c] > 0.0) != (values[base] > 0.0):
			return false
	return true


## How far along the grid edge (direction step, from the surface's crossing at) a quad's
## two triangles meet that edge's line: 0 where the mesh passes through the crossing,
## INF if the line misses both.
static func _miss(vertices: PackedVector3Array, quad: PackedInt32Array, at: Vector3, step: Vector3) -> float:
	var best: float = INF
	for t: int in [0, 3]:
		var hit: Variant = Geometry3D.segment_intersects_triangle(at - step, at + step,
				vertices[quad[t]], vertices[quad[t + 1]], vertices[quad[t + 2]])
		if hit != null:
			best = minf(best, (hit as Vector3).distance_to(at))
	return best


## A vertex in a cell on the grid's x or z side pushed onto the side, as SurfaceNets does,
## so the ground mesh meets the flat slabs round it.
static func _on_sides(p: Vector3, grid_origin: Vector3, cell: float, i: int, k: int, cells: Vector3i) -> Vector3:
	if i == 0:
		p.x = grid_origin.x
	elif i == cells.x - 1:
		p.x = grid_origin.x + cells.x * cell
	if k == 0:
		p.z = grid_origin.z
	elif k == cells.z - 1:
		p.z = grid_origin.z + cells.z * cell
	return p


## A cell's vertex as SurfaceNets places it: at the average of the crossings, the normal
## down the gradient across the cell (the caller snaps it to the grid's sides).
static func _add_smooth_vertex(field: CaveField, corner: PackedFloat32Array, origin: Vector3,
		vertices: PackedVector3Array, normals: PackedVector3Array) -> void:
	var sum := Vector3.ZERO
	var crossings: int = 0
	for edge: Vector2i in SurfaceNets.EDGES:
		var a: float = corner[edge.x]
		var b: float = corner[edge.y]
		if (a > 0.0) == (b > 0.0):
			continue
		sum += Vector3(SurfaceNets.CORNERS[edge.x]).lerp(Vector3(SurfaceNets.CORNERS[edge.y]), a / (a - b))
		crossings += 1
	vertices.append(origin + sum / crossings * field.cell)
	var gradient := Vector3(
		corner[1] - corner[0] + corner[3] - corner[2] + corner[5] - corner[4] + corner[7] - corner[6],
		corner[2] - corner[0] + corner[3] - corner[1] + corner[6] - corner[4] + corner[7] - corner[5],
		corner[4] - corner[0] + corner[5] - corner[1] + corner[6] - corner[2] + corner[7] - corner[3])
	normals.append(-gradient.normalized() if gradient.length_squared() > 1e-12 else Vector3.UP)


## Normals split at creases: each triangle corner gets the average of the face normals
## round that vertex that are within angle of its own face's (area weighted), so flat
## faces meet at a sharp edge and gentle curves stay smooth. With a "crisp" array, only
## crisp vertices split; the rest average every face round them (smooth). Unindexed result.
static func crease(surface: Dictionary, angle: float) -> Dictionary:
	var old: PackedVector3Array = surface["vertices"]
	var old_indices: PackedInt32Array = surface["indices"]
	var faces := PackedVector3Array()  # area-weighted face normals, pointing into the air
	var around: Array[PackedInt32Array] = []
	around.resize(old.size())
	for t: int in range(0, old_indices.size(), 3):
		var a: Vector3 = old[old_indices[t]]
		var b: Vector3 = old[old_indices[t + 1]]
		var c: Vector3 = old[old_indices[t + 2]]
		faces.append((c - a).cross(b - a))
		for n: int in 3:
			around[old_indices[t + n]].append(t / 3)
	var limit: float = cos(angle)
	var sharp: PackedByteArray = surface.get("crisp", PackedByteArray())
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	vertices.resize(old_indices.size())
	normals.resize(old_indices.size())
	indices.resize(old_indices.size())
	for t: int in range(0, old_indices.size(), 3):
		var own: Vector3 = faces[t / 3].normalized()
		for n: int in 3:
			var vertex: int = old_indices[t + n]
			var sum := Vector3.ZERO
			var splits: bool = sharp.is_empty() or sharp[vertex] > 0
			for f: int in around[vertex]:
				if not splits or faces[f].normalized().dot(own) >= limit:
					sum += faces[f]
			vertices[t + n] = old[vertex]
			normals[t + n] = sum.normalized() if sum.length_squared() > 1e-20 else own
			indices[t + n] = t + n
	return {"vertices": vertices, "normals": normals, "indices": indices}
