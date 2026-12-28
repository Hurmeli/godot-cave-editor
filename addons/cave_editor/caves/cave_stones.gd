@tool
class_name CaveStones
extends Node3D
## Loose stones on a cave's floor, too small for the rock's grid (0.5 m cells blur
## anything under about a metre): placeholder rock meshes, not shapes. Each stone is
## Vector4(x, y, z, size) in this node's space: a point a little above the floor it lies
## on, and its longest side. The baker (CaveBaker) drops each one onto the baked floor
## below that point, sinks it in a little and builds it into the bake: one MultiMesh per
## rock variant, and collision (and navmesh) for the stones big enough to trip over.
## A stone whose point is in rock, or with no floor within DROP below, is left out.

## Rock variants: knobbly spheres, flat shaded.
const VARIANTS: int = 5
const DROP: float = 3.0
## Height as a share of the longest side, and the shortest side's share.
const FLAT := Vector2(0.45, 0.75)
const NARROW := Vector2(0.6, 0.95)
## Sunk this share of its height into the floor (the baked mesh strays up to
## CaveRock.mesh_error from the sampled floor, and stones look bedded in).
const SINK: float = 0.3
const TILT: float = 0.25
## Stones this big and over collide and are on the navmesh; smaller ones are walked through.
const COLLIDE_SIZE: float = 0.5

@export var stones := PackedVector4Array()
## Picks each stone's variant, turn and proportions.
@export var look_seed: int = 1


## Each stone that lands: {"transform": in cave space, "variant": int, "size": float}.
## to_cave is this node's transform in the CaveRock's space; field the sampled rock.
func placed(to_cave: Transform3D, field: CaveField) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	var rng := RandomNumberGenerator.new()
	for n: int in stones.size():
		var stone: Vector4 = stones[n]
		rng.seed = hash([look_seed, n])
		var at: Vector3 = to_cave * Vector3(stone.x, stone.y, stone.z)
		var floor_y: float = field.floor_under(at, DROP)
		if is_nan(floor_y):
			continue
		var size: float = stone.w
		var scale := Vector3(size, size * rng.randf_range(FLAT.x, FLAT.y), size * rng.randf_range(NARROW.x, NARROW.y))
		var basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU)) \
				* Basis.from_euler(Vector3(rng.randf_range(-TILT, TILT), 0.0, rng.randf_range(-TILT, TILT))) \
				* Basis.from_scale(scale)
		var origin := Vector3(at.x, floor_y + scale.y * (0.5 - SINK), at.z)
		found.append({"transform": Transform3D(basis, origin), "variant": rng.randi_range(0, VARIANTS - 1),
				"size": size})
	return found


## The rock variants, a metre across, flat shaded, with vertex colour 0 (rock, never
## grass, under the cave rock shader).
static func rock_meshes(material: Material) -> Array[ArrayMesh]:
	var meshes: Array[ArrayMesh] = []
	for variant: int in VARIANTS:
		var sphere := SphereMesh.new()
		sphere.radius = 0.5
		sphere.height = 1.0
		sphere.radial_segments = 7
		sphere.rings = 4
		var arrays: Array = sphere.get_mesh_arrays()
		var source: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var noise := FastNoiseLite.new()
		noise.seed = 1000 + variant
		noise.frequency = 1.6
		# Pushed in and out by noise at each corner's position, so corners the sphere
		# repeats along its seam and at its poles move together and it stays closed.
		var moved := PackedVector3Array()
		for v: Vector3 in source:
			moved.append(v * (1.0 + 0.35 * noise.get_noise_3dv(v)))
		var vertices := PackedVector3Array()
		var normals := PackedVector3Array()
		for k: int in range(0, indices.size(), 3):
			var a: Vector3 = moved[indices[k]]
			var b: Vector3 = moved[indices[k + 1]]
			var c: Vector3 = moved[indices[k + 2]]
			var cross: Vector3 = (c - a).cross(b - a)
			if cross.length_squared() < 1e-10:
				continue  # the sphere's rings close on its poles in triangles with no area
			# Outwards (the stone is round enough that its middle is inside every face).
			var normal: Vector3 = cross.normalized()
			if normal.dot(a + b + c) < 0.0:
				normal = -normal
			vertices.append_array([a, b, c])
			normals.append_array([normal, normal, normal])
		var colors := PackedColorArray()
		colors.resize(vertices.size())
		colors.fill(Color(0, 0, 0))
		var out: Array = []
		out.resize(Mesh.ARRAY_MAX)
		out[Mesh.ARRAY_VERTEX] = vertices
		out[Mesh.ARRAY_NORMAL] = normals
		out[Mesh.ARRAY_COLOR] = colors
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out)
		mesh.surface_set_material(0, material)
		meshes.append(mesh)
	return meshes


## The variant's triangles, for collision.
static func faces_of(mesh: ArrayMesh) -> PackedVector3Array:
	return mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
