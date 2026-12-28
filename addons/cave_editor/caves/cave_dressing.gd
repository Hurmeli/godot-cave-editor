class_name CaveDressing
extends RefCounted
## What a cave is of: ordinary Godot materials (StandardMaterial3D) on the whole of it (CaveRock's
## Materials) and on single rooms and passages (theirs).
##
## The cave's own are given to the baked rock's shader when it is loaded, so they need no bake. A room's
## or passage's do: the bake gives the triangles of its surface to a surface of the mesh of its own
## (CaveSettings.DRESSED_SHADER), one for each set of materials, and its edge fades into the rock round it.
## Caves without any have one surface, as before.
##
## On natural shapes a picture is projected from the three axes, as rock without UVs needs. On built ones
## (CaveForm.BUILT) it follows the walls round the room and along the corridor, so that rows of bricks run
## level and turn the corners: picture_at() of the shape, baked as UVs in metres.
##
## Of a material its colour, its picture (Albedo), its normal map with its strength, its roughness, its
## Metallic and UV1 Scale (x: pictures to a metre) are used.

## What a room and a passage have of their own, and the cave: the property, and what it is called in the
## shaders.
const OWN: Dictionary[StringName, String] = {&"wall_material": "own_wall", &"floor_material": "own_floor", &"roof_material": "own_roof"}
const CAVES: Dictionary[StringName, String] = {&"rock_material": "all_rock", &"floor_material": "all_floor", &"ground_material": "all_ground"}
## Surfaces this near level (the up axis of the way they face) are floor or roof, the rest is wall.
const LEVEL: float = 0.7
## A natural shape's materials go over into the rock round it so far to either side of where they meet; a
## built one's end there, but for what is left of them this far outside it (metres).
const FADES: float = 0.5
const LEFT: float = 0.6
## Rock further than this from a shape is not its surface (metres): what joins and simplifying move it by.
const NEAR: float = 1.2
## A triangle is a built shape's within this of it (metres).
const BUILT_NEAR: float = 0.4
## And a built room's floor within this: what a passage leaves of it that runs in at the same height.
const FLOOR_NEAR: float = 0.2
## The open ground is what lies level within this of its height (metres; it dips by a mouth). It is a built shape's only where it is as
## near to that and has the shape's air over it (its floor), and takes none of what fades into the rock beside a
## shape: it is flat, in triangles many metres long, and would have it all over them.
const GROUND: float = 0.6
const AS_NEAR: float = 0.02
const OVER_IT: float = 0.3
## A corner this near a seam is on it (metres): no slivers.
const ON_SEAM: float = 0.02


## A shape with materials of its own: the shape, the box its surface is in, which set of materials.
class Dressed:
	var shape: Object
	var box: AABB
	var built: bool
	var kind: int


## The sets of materials there are and the shapes of each, for one mesh.
class Wardrobe:
	var dressed: Array[Dressed] = []
	var bare: Array[Array] = []  # [shape, box] of the others
	## Of each set: {own_wall, own_floor, own_roof: BaseMaterial3D or null, built}.
	var kinds: Array[Dictionary] = []


## The triangles of one set of materials.
class Cloth:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var laid := PackedVector2Array()


## The rooms and passages among a cave's shapes that have materials of their own, or null. Call after the
## shapes are prepared. A pillar is of what the room it stands in is of, a bridge of what its passage is.
static func of(shapes: Array) -> Wardrobe:
	var made := Wardrobe.new()
	for entry: Array in shapes:
		var shape: Object = entry[0]
		var box: AABB = (shape.bounds(entry[1]) as AABB).grow(NEAR + CaveForm.roughness_of(shape))
		var owner: Object = _owner(shape)
		var kind: Dictionary = {"built": shape.has_method(&"picture_at") and shape.get(&"crisp") == true}
		for what: StringName in OWN:
			kind[OWN[what]] = owner.get(what)
		if OWN.values().all(func(part: String) -> bool: return kind[part] == null):
			made.bare.append([shape, box])
			continue
		if not made.kinds.has(kind):
			made.kinds.append(kind)
		var one := Dressed.new()
		one.shape = shape
		one.box = box
		one.built = kind["built"]
		one.kind = made.kinds.find(kind)
		made.dressed.append(one)
	return made if not made.dressed.is_empty() else null


## Whose materials a shape has.
static func _owner(shape: Object) -> Object:
	if shape is CavePassage.Deck:
		return (shape as CavePassage.Deck).passage
	if shape is CavePillar and not (shape as CavePillar).holders().is_empty():
		return (shape as CavePillar).holders()[0]
	return shape


## The mesh of a baked surface with `bare` on the cave's own rock and a surface more for each set of
## materials. `colors` are its vertices' (CaveBaker._mesh); their green is how much of the materials there
## is, their blue 1 where the UVs are to be used. `ground`: its height at (x, z), or flat at 0.
static func mesh(vertices: PackedVector3Array, normals: PackedVector3Array, indices: PackedInt32Array, colors: PackedColorArray,
		wardrobe: Wardrobe, bare: ShaderMaterial, noise: FastNoiseLite, amplitude: float, ground: Callable = Callable()) -> ArrayMesh:
	var rest := PackedInt32Array()
	var parted: Dictionary = _cut_at_seams(vertices, normals, colors, indices, wardrobe)
	if not parted.is_empty():
		vertices = parted["vertices"]
		normals = parted["normals"]
		colors = parted["colors"]
		indices = parted["indices"]
	var sets: Array[Cloth] = []
	for kind: Dictionary in wardrobe.kinds:
		sets.append(Cloth.new())
	var shares: Dictionary[int, PackedFloat32Array] = {}  # by the vertex, of each of the natural sets
	for t: int in range(0, indices.size(), 3):
		var corners: Array[Vector3] = [vertices[indices[t]], vertices[indices[t + 1]], vertices[indices[t + 2]]]
		var box := AABB(corners[0], Vector3.ZERO).expand(corners[1]).expand(corners[2])
		var near: Array[Dressed] = wardrobe.dressed.filter(func(one: Dressed) -> bool: return one.box.intersects(box))
		if near.is_empty():
			rest.append_array(indices.slice(t, t + 3))
			continue
		var facing: Vector3 = (corners[2] - corners[0]).cross(corners[1] - corners[0]).normalized()
		var middle: Vector3 = (corners[0] + corners[1] + corners[2]) / 3.0
		var off_ground: float = absf(middle.y - (ground.call(middle.x, middle.z) as float if ground.is_valid() else 0.0)) if facing.y > LEVEL else INF
		var whose: Dressed = _built_here(middle, near, wardrobe, noise, amplitude, off_ground, facing.y > LEVEL)
		var share := Vector3.ONE
		if whose == null and off_ground < GROUND:
			rest.append_array(indices.slice(t, t + 3))
			continue
		if whose == null:
			var best: float = 0.05
			var on_built: bool = near.any(func(one: Dressed) -> bool: return one.built) \
					and _bare_is_built(middle, wardrobe, noise, amplitude)
			for one: Dressed in near:
				if one.built and on_built:
					continue  # what is left of it lies on natural rock only
				var now := Vector3.ZERO
				for n: int in 3:
					if one.built:
						now[n] = 1.0 - smoothstep(0.0, LEFT, absf(one.shape.distance(corners[n], 0.0)))
					else:
						if not shares.has(indices[t + n]):
							shares[indices[t + n]] = _shares(corners[n], wardrobe, noise, amplitude)
						now[n] = shares[indices[t + n]][one.kind]
				if now.x + now.y + now.z > best:
					best = now.x + now.y + now.z
					share = now
					whose = one
			if whose == null:
				rest.append_array(indices.slice(t, t + 3))
				continue
			if not whose.built:  # where two sets meet, neither goes over into the bare rock
				for n: int in 3:
					for other: float in shares[indices[t + n]]:
						share[n] = maxf(share[n], other)
		var laid := PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
		if whose.built:
			var whole: float = whose.shape.picture_round()
			for n: int in 3:
				laid[n] = whose.shape.picture_at(corners[n], facing, middle)
				if whole > 0.0 and n > 0 and absf(facing.y) <= LEVEL:  # over the place where it starts again
					laid[n].x -= roundf((laid[n].x - laid[0].x) / whole) * whole
		var into: Cloth = sets[whose.kind]
		for n: int in 3:
			into.vertices.append(corners[n])
			into.normals.append(normals[indices[t + n]])
			var color: Color = colors[indices[t + n]]
			into.colors.append(Color(color.r, share[n], 1.0 if whose.built else 0.0, color.a))
			into.laid.append(laid[n])
	var made := ArrayMesh.new()
	_add_bare(made, vertices, normals, rest, colors, bare)
	for k: int in sets.size():
		if sets[k].vertices.is_empty():
			continue
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = sets[k].vertices
		arrays[Mesh.ARRAY_NORMAL] = sets[k].normals
		arrays[Mesh.ARRAY_COLOR] = sets[k].colors
		arrays[Mesh.ARRAY_TEX_UV] = sets[k].laid
		made.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		made.surface_set_material(made.get_surface_count() - 1, _look(bare, wardrobe.kinds[k]))
	return made


## The surface with its triangles cut where a built corridor's pieces meet (CavePassage.seams) and at a
## built room's walls (CaveRoom.seams), so that each has its picture from one of them; empty if there is nothing to cut. What is drawn only: the surface stays the
## same, and so do its collision and navmesh. An edge is cut or not by where it is alone, so nothing opens.
static func _cut_at_seams(vertices: PackedVector3Array, normals: PackedVector3Array, colors: PackedColorArray,
		indices: PackedInt32Array, wardrobe: Wardrobe) -> Dictionary:
	var bounds := AABB()
	for n: int in vertices.size():
		bounds = AABB(vertices[0], Vector3.ZERO) if n == 0 else bounds.expand(vertices[n])
	var seams: Array[Array] = []  # [shape, its seam]
	var cutting: Array[Array] = wardrobe.bare.filter(func(entry: Array) -> bool: return entry[0] is CaveRoom and entry[0].crisp)
	for one: Dressed in wardrobe.dressed:
		if one.built and one.shape.has_method(&"seams"):
			cutting.append([one.shape, one.box])
	for entry: Array in cutting:
		if (entry[1] as AABB).intersects(bounds):
			for seam: CavePassage.Seam in entry[0].seams():
				if seam.box.intersects(bounds):
					seams.append([entry[0], seam])
	if seams.is_empty():
		return {}
	var made: Dictionary = {"vertices": vertices.duplicate(), "normals": normals.duplicate(), "colors": colors.duplicate()}
	var points: PackedVector3Array = made["vertices"]
	var ways: PackedVector3Array = made["normals"]
	var shades: PackedColorArray = made["colors"]
	var all := PackedInt32Array(indices)
	for entry: Array in seams:
		var seam: CavePassage.Seam = entry[1]
		var places: Dictionary[Vector2i, int] = {}  # the new corner on an edge, by its two (-1: not cut)
		var more := PackedInt32Array()
		for t: int in range(0, all.size(), 3):
			var corners: Array[int] = [all[t], all[t + 1], all[t + 2]]
			var off := Vector3(seam.plane.distance_to(points[corners[0]]), seam.plane.distance_to(points[corners[1]]),
					seam.plane.distance_to(points[corners[2]]))
			if off[off.max_axis_index()] < ON_SEAM or off[off.min_axis_index()] > -ON_SEAM:
				continue
			if not seam.box.intersects(AABB(points[corners[0]], Vector3.ZERO).expand(points[corners[1]]).expand(points[corners[2]])):
				continue
			var cuts: Array[int] = [-1, -1, -1]
			for side: int in 3:
				var a: int = corners[side]
				var b: int = corners[(side + 1) % 3]
				if minf(off[side], off[(side + 1) % 3]) > -ON_SEAM or maxf(off[side], off[(side + 1) % 3]) < ON_SEAM:
					continue
				var edge := Vector2i(mini(a, b), maxi(a, b))
				if not places.has(edge):
					places[edge] = -1
					# From the same end whichever triangle asks, for the same point to the last bit.
					var first: int = a if points[a] < points[b] else b
					var last: int = b if first == a else a
					var share: float = seam.plane.distance_to(points[first]) \
							/ (seam.plane.distance_to(points[first]) - seam.plane.distance_to(points[last]))
					var at: Vector3 = points[first].lerp(points[last], share)
					if entry[0].on_seam(seam, at):
						places[edge] = points.size()
						points.append(at)
						ways.append(ways[first].lerp(ways[last], share).normalized())
						shades.append(shades[first].lerp(shades[last], share))
				cuts[side] = places[edge]
			var parts: PackedInt32Array = _parted(corners, cuts)
			for n: int in parts.size():
				if n < 3:
					all[t + n] = parts[n]
				else:
					more.append(parts[n])
		all.append_array(more)
	made["indices"] = all
	return made


## A triangle in the parts its cut sides (the new corner on each, or -1; one or two) make of it.
static func _parted(corners: Array[int], cuts: Array[int]) -> PackedInt32Array:
	for side: int in 3:
		var a: int = corners[side]
		var b: int = corners[(side + 1) % 3]
		var c: int = corners[(side + 2) % 3]
		var ab: int = cuts[side]
		var bc: int = cuts[(side + 1) % 3]
		if ab >= 0 and bc >= 0:
			return PackedInt32Array([ab, b, bc, a, ab, bc, a, bc, c])
		if ab >= 0 and cuts[(side + 2) % 3] < 0:
			return PackedInt32Array([a, ab, c, ab, b, c])
	return PackedInt32Array(corners)


## The triangles left on the cave's own rock, with the vertices they use.
static func _add_bare(into: ArrayMesh, vertices: PackedVector3Array, normals: PackedVector3Array, rest: PackedInt32Array,
		colors: PackedColorArray, material: ShaderMaterial) -> void:
	if rest.is_empty():
		return
	var places: Dictionary[int, int] = {}
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	var kept := PackedVector3Array()
	var facing := PackedVector3Array()
	var shades := PackedColorArray()
	for n: int in rest.size():
		var v: int = rest[n]
		if not places.has(v):
			places[v] = kept.size()
			kept.append(vertices[v])
			facing.append(normals[v])
			shades.append(colors[v])
		rest[n] = places[v]
	arrays[Mesh.ARRAY_VERTEX] = kept
	arrays[Mesh.ARRAY_NORMAL] = facing
	arrays[Mesh.ARRAY_COLOR] = shades
	arrays[Mesh.ARRAY_INDEX] = rest
	into.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	into.surface_set_material(into.get_surface_count() - 1, material)


## The built shape a triangle is of, by its middle: the nearest, if neither a bare rock's shape nor the open ground
## (so far off, INF for what is not level) is nearer. Null: none.
static func _built_here(middle: Vector3, near: Array[Dressed], wardrobe: Wardrobe, noise: FastNoiseLite, amplitude: float, off_ground: float, level: bool) -> Dressed:
	var found: Dressed = null
	var best: float = BUILT_NEAR
	var floor_of_room: bool = false
	for one: Dressed in near:
		if one.built and one.box.has_point(middle):
			var off: float = absf(one.shape.distance(middle, 0.0))
			if off_ground < GROUND and (off > off_ground + AS_NEAR or one.shape.distance(middle + Vector3.UP * OVER_IT, 0.0) > 0.0):
				continue
			var in_room: bool = level and one.shape is CaveRoom and off < FLOOR_NEAR and one.shape.distance(middle + Vector3.UP * OVER_IT, 0.0) < 0.0
			# Two floors at one height: a room's, not that of a passage running in over it; else the first shape's, or they would be mixed.
			if (in_room and not floor_of_room) or (off < best - 0.01 and in_room == floor_of_room):
				best = off
				found = one
				floor_of_room = in_room
	if found == null:
		return null
	for one: Dressed in near:
		if not one.built and not (floor_of_room and one.shape is CavePassage) and _off(one.shape, one.box, middle, noise, amplitude) < best - 0.02:
			return null
	return found if _bare_off(middle, wardrobe, noise, amplitude, floor_of_room) >= best - 0.02 else null


## How much of each set a point of the surface is of, by which shape's surface it is nearest to (0 to 1);
## 0 for the built ones, which go by the triangle.
static func _shares(p: Vector3, wardrobe: Wardrobe, noise: FastNoiseLite, amplitude: float) -> PackedFloat32Array:
	var found := PackedFloat32Array()
	found.resize(wardrobe.kinds.size())
	var bare: float = _bare_off(p, wardrobe, noise, amplitude)
	for one: Dressed in wardrobe.dressed:
		if one.built or not one.box.has_point(p):
			continue
		var off: float = _off(one.shape, one.box, p, noise, amplitude)
		var share: float = clampf(0.5 + (bare - off) / (2.0 * FADES), 0.0, 1.0) * (1.0 - smoothstep(NEAR * 0.5, NEAR, off))
		found[one.kind] = maxf(found[one.kind], share)
	return found


## Is the nearest surface with no materials of its own a built one?
static func _bare_is_built(p: Vector3, wardrobe: Wardrobe, noise: FastNoiseLite, amplitude: float) -> bool:
	var best: float = INF
	var built: bool = false
	for entry: Array in wardrobe.bare:
		var off: float = _off(entry[0], entry[1], p, noise, amplitude)
		if off < best:
			best = off
			built = CaveForm.of(entry[0]) == CaveForm.Kind.BUILT
	return built


## How far a point is from the nearest surface of a shape with no materials of its own (metres); of a room only, if asked.
static func _bare_off(p: Vector3, wardrobe: Wardrobe, noise: FastNoiseLite, amplitude: float, no_passages: bool = false) -> float:
	var best: float = INF
	for entry: Array in wardrobe.bare:
		if no_passages and entry[0] is CavePassage:
			continue
		best = minf(best, _off(entry[0], entry[1], p, noise, amplitude))
	return best


static func _off(shape: Object, box: AABB, p: Vector3, noise: FastNoiseLite, amplitude: float) -> float:
	if not box.has_point(p):
		return INF
	return absf(shape.distance(p, amplitude * noise.get_noise_3d(p.x, p.y * CaveField.STRATA, p.z)))


## The shader's material for a set of materials, over the cave's own rock. It keeps the materials
## themselves, so that dress() can give them again as they are by then.
static func _look(bare: ShaderMaterial, kind: Dictionary) -> ShaderMaterial:
	var look: ShaderMaterial = bare.duplicate()
	look.shader = load(CaveSettings.of(CaveSettings.DRESSED_SHADER))
	for part: String in OWN.values():
		var of_it: BaseMaterial3D = kind[part] if part != "own_roof" or kind["own_roof"] != null else kind["own_wall"]
		give(look, part, of_it)
		if of_it != null:
			look.set_meta(part, of_it)
	return look


## The same with one material for all of it.
static func look_all_of(bare: ShaderMaterial, of_it: BaseMaterial3D) -> ShaderMaterial:
	return _look(bare, {"own_wall": of_it, "own_floor": of_it, "own_roof": of_it})


## Gives a material to one of a shader's parts ("own_wall", "all_rock", ...); null takes it away.
static func give(look: ShaderMaterial, part: String, from: BaseMaterial3D) -> void:
	look.set_shader_parameter(part + "_on", from != null)
	if from == null:
		return
	var all: Dictionary[String, Variant] = told(from)
	for what: String in all:
		look.set_shader_parameter("%s_%s" % [part, what], all[what])


## What the shaders are told of a material (coat.gdshaderinc); of none, plain white.
static func told(from: BaseMaterial3D) -> Dictionary[String, Variant]:
	if from == null:
		return {"tint": Color.WHITE, "picture": null, "normal": null, "bumps": 0.0, "rough": 1.0, "repeat": 1.0, "metal": 0.0}
	return {"tint": from.albedo_color, "picture": from.albedo_texture, "normal": from.normal_texture if from.normal_enabled else null,
			"bumps": from.normal_scale if from.normal_enabled else 0.0, "rough": from.roughness, "repeat": from.uv1_scale.x, "metal": from.metallic}


## The shader materials of a baked rock's mesh.
static func looks_of(rock: MeshInstance3D) -> Array[ShaderMaterial]:
	var found: Array[ShaderMaterial] = []
	if rock != null and rock.mesh != null:
		for k: int in rock.mesh.get_surface_count():
			if rock.mesh.surface_get_material(k) is ShaderMaterial:
				found.append(rock.mesh.surface_get_material(k))
	return found


## Gives a loaded bake, or a cell of one, the materials of its cave and of its rooms as they are now.
static func dress(baked: Node, rock: CaveRock) -> void:
	for body: String in ["Rock/Mesh", "Ground", "Stones", "Frames/Mesh"]:
		var part: Node = baked.get_node_or_null(body)
		if part == null:
			continue
		for look: ShaderMaterial in looks_of(part as MeshInstance3D) + _looks_under(part):
			for what: StringName in CAVES:
				if rock.get(what) != null or look.get_shader_parameter(CAVES[what] + "_on") == true:
					give(look, CAVES[what], rock.get(what))
			for own: String in OWN.values():
				if look.has_meta(own):
					give(look, own, look.get_meta(own))


## The shader materials of the flat ground's boxes and of loose stones.
static func _looks_under(body: Node) -> Array[ShaderMaterial]:
	var found: Array[ShaderMaterial] = []
	for child: Node in body.get_children():
		var drawn: Mesh = (child as MeshInstance3D).mesh if child is MeshInstance3D \
				else (child as MultiMeshInstance3D).multimesh.mesh if child is MultiMeshInstance3D else null
		if drawn != null and drawn.surface_get_material(0) is ShaderMaterial:
			found.append(drawn.surface_get_material(0))
	return found


## What the cave's own materials and those of its rooms are now, for a cell's key; empty without any.
static func state(rock: CaveRock) -> Array:
	var found: Array = []
	var nodes: Array[Node] = [rock]
	nodes.append_array(rock.find_children("*", "Path3D", true, false))
	for node: Node in nodes:
		for what: StringName in (CAVES if node is CaveRock else OWN):
			var of_it := node.get(what) as BaseMaterial3D
			if of_it != null:
				found.append([node.name, what, of_it.albedo_color, of_it.roughness if of_it.metallic == 0.0 else Vector2(of_it.roughness, of_it.metallic), of_it.uv1_scale, of_it.normal_scale if of_it.normal_enabled else 0.0,
						of_it.albedo_texture.resource_path if of_it.albedo_texture != null else "",
						of_it.normal_texture.resource_path if of_it.normal_texture != null else ""])
	return found


## What a cave's materials are, for a bake that keeps them with it (a cave's copy in the world has no
## CaveRock to give them).
static func give_all(look: ShaderMaterial, rock: CaveRock) -> void:
	for what: StringName in CAVES:
		if rock.get(what) != null:
			give(look, CAVES[what], rock.get(what))
