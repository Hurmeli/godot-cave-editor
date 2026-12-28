class_name SurfaceNets
extends RefCounted
## Meshes a CaveField's surface (where it crosses zero) with surface nets: one vertex in
## each grid cell the surface passes through, at the average of where it crosses the cell's
## edges, and one quad across each grid edge it crosses. Gives a smooth, closed, shared-
## vertex mesh that faces the air.
##
## Vertices in cells on the grid's x and z sides are pushed onto the side, so the ground
## mesh ends exactly at the grid's edge and flat ground placed round it meets it.

const CORNERS: Array[Vector3i] = [
	Vector3i(0, 0, 0), Vector3i(1, 0, 0), Vector3i(0, 1, 0), Vector3i(1, 1, 0),
	Vector3i(0, 0, 1), Vector3i(1, 0, 1), Vector3i(0, 1, 1), Vector3i(1, 1, 1),
]
## The 12 cell edges as pairs of CORNERS indices.
const EDGES: Array[Vector2i] = [
	Vector2i(0, 1), Vector2i(2, 3), Vector2i(4, 5), Vector2i(6, 7),
	Vector2i(0, 2), Vector2i(1, 3), Vector2i(4, 6), Vector2i(5, 7),
	Vector2i(0, 4), Vector2i(1, 5), Vector2i(2, 6), Vector2i(3, 7),
]
## Twice a triangle's area, squared, below which it is left out (square metres, squared).
const MIN_AREA: float = 1e-8
const AXES: Array[Vector3i] = [Vector3i(1, 0, 0), Vector3i(0, 1, 0), Vector3i(0, 0, 1)]


## Returns {vertices: PackedVector3Array, normals: PackedVector3Array, indices: PackedInt32Array}
## in cave space. Triangles are wound clockwise seen from the air (Godot's front face).
static func build(field: CaveField) -> Dictionary:
	return build_owned(field, field.size, Vector3i.ZERO, field.size)


## The same for one part of a cave's grid (CaveField.sample_part, a cell bake's cube):
## field holds the part's points, whole_size is the whole grid's number of points, and only
## the quads of grid edges starting at the whole grid's points own_lo up to (not
## including) own_hi are made. Parts that share out the whole grid's points between them
## make, together, exactly the whole mesh: the same triangles, at the same positions (a
## vertex is worked out from the whole grid's origin and indices, whichever part makes
## it). field must hold the points from own_lo - 1 to own_hi (as far as the grid goes).
## Vertices in cells on the whole grid's x and z sides are pushed onto the side.
static func build_owned(field: CaveField, whole_size: Vector3i, own_lo: Vector3i, own_hi: Vector3i) -> Dictionary:
	var size: Vector3i = field.size
	var offset: Vector3i = field.offset
	# A whole field (offset zero) may have been made without grid_origin (CaveBaker._deeper).
	var grid_origin: Vector3 = field.origin if offset == Vector3i.ZERO else field.grid_origin
	var cells := Vector3i(size.x - 1, size.y - 1, size.z - 1)
	var whole_cells: Vector3i = whole_size - Vector3i.ONE
	var values: PackedFloat32Array = field.values
	var cell_vertex := PackedInt32Array()
	cell_vertex.resize(cells.x * cells.y * cells.z)
	cell_vertex.fill(-1)
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var corner_offsets := PackedInt32Array()
	for c: Vector3i in CORNERS:
		corner_offsets.append(c.x + size.x * (c.y + size.y * c.z))
	var region_end: Vector3 = grid_origin + Vector3(whole_size - Vector3i.ONE) * field.cell
	var corner := PackedFloat32Array()
	corner.resize(8)
	# Only the cells the owned quads use: from own_lo - 1 to own_hi - 1.
	var cell_from: Vector3i = (own_lo - Vector3i.ONE - offset).max(Vector3i.ZERO)
	var cell_to: Vector3i = (own_hi - offset).min(cells)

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
				var sum := Vector3.ZERO
				var crossings: int = 0
				for edge: Vector2i in EDGES:
					var a: float = corner[edge.x]
					var b: float = corner[edge.y]
					if (a > 0.0) == (b > 0.0):
						continue
					var t: float = a / (a - b)
					sum += Vector3(CORNERS[edge.x]).lerp(Vector3(CORNERS[edge.y]), t)
					crossings += 1
				var local: Vector3 = sum / crossings
				var g: Vector3i = offset + Vector3i(i, j, k)
				var p: Vector3 = grid_origin + (Vector3(g) + local) * field.cell
				if g.x == 0:
					p.x = grid_origin.x
				elif g.x == whole_cells.x - 1:
					p.x = region_end.x
				if g.z == 0:
					p.z = grid_origin.z
				elif g.z == whole_cells.z - 1:
					p.z = region_end.z
				# Gradient across the cell; rock is positive, so the air is down the gradient.
				var gradient := Vector3(
					corner[1] - corner[0] + corner[3] - corner[2] + corner[5] - corner[4] + corner[7] - corner[6],
					corner[2] - corner[0] + corner[3] - corner[1] + corner[6] - corner[4] + corner[7] - corner[5],
					corner[4] - corner[0] + corner[5] - corner[1] + corner[6] - corner[2] + corner[7] - corner[3])
				cell_vertex[i + cells.x * (j + cells.y * k)] = vertices.size()
				vertices.append(p)
				normals.append(-gradient.normalized() if gradient.length_squared() > 1e-12 else Vector3.UP)

	var indices := PackedInt32Array()
	for axis: int in 3:
		var step: Vector3i = AXES[axis]
		var u: Vector3i = AXES[(axis + 1) % 3]
		var v: Vector3i = AXES[(axis + 2) % 3]
		var step_offset: int = step.x + size.x * (step.y + size.y * step.z)
		# Edges from whole-grid points own_lo .. own_hi whose four cells exist in the whole grid.
		var from: Vector3i = own_lo.max(u + v)
		var to: Vector3i = own_hi.min(whole_cells)
		for gk: int in range(from.z, to.z):
			for gj: int in range(from.y, to.y):
				for gi: int in range(from.x, to.x):
					var point := Vector3i(gi, gj, gk) - offset
					var base: int = point.x + size.x * (point.y + size.y * point.z)
					var a: float = values[base]
					var b: float = values[base + step_offset]
					if (a > 0.0) == (b > 0.0):
						continue
					var c00: int = _cell(cell_vertex, cells, point - u - v)
					var c10: int = _cell(cell_vertex, cells, point - v)
					var c11: int = _cell(cell_vertex, cells, point)
					var c01: int = _cell(cell_vertex, cells, point - u)
					# In this order the quad's normal is +axis (u x v = axis). Rock at the
					# edge's start means air toward +axis, so flip to face it clockwise.
					var quad := PackedInt32Array([c00, c11, c10, c00, c01, c11]) if a > 0.0 \
							else PackedInt32Array([c00, c10, c11, c00, c11, c01])
					for t: int in [0, 3]:
						# A grid point exactly on the surface puts neighbouring cells' vertices
						# in one place; leave out the flat triangles that makes.
						var p0: Vector3 = vertices[quad[t]]
						if (vertices[quad[t + 1]] - p0).cross(vertices[quad[t + 2]] - p0).length_squared() > MIN_AREA:
							indices.append_array(quad.slice(t, t + 3))
	return {"vertices": vertices, "normals": normals, "indices": indices}


static func _cell(cell_vertex: PackedInt32Array, cells: Vector3i, c: Vector3i) -> int:
	return cell_vertex[c.x + cells.x * (c.y + cells.y * c.z)]
