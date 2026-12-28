class_name CaveBaker
extends RefCounted
## Bakes a CaveRock's shapes into the scene its runtime loads (CaveRock.baked_path()):
##   Rock        StaticBody3D (layer world) with the meshed rock (cave_rock.gdshader: grass
##               on open ground that faces up, rock everywhere else) and its trimesh collision
##   Ground      StaticBody3D: four flat slabs round the baked area out to
##               CaveRock.ground_extent, top at y = 0, and a block under the baked area.
##               They reach SLAB_BELOW under the baked area, so the rock is closed on every
##               side: the baked mesh alone is open at the grid's sides and bottom, and
##               SDFGI then sees open space behind the cave walls and lights them through.
##   Dark        MeshInstance3D: a black skin inside the rock, DARK_DEPTH under every
##               surface, and black boxes inside the slabs and the block. The rock is a
##               hollow shell to SDFGI: sunlight on the grass is read from underneath too,
##               fills the hollow and lights the cave's walls from behind (the whole cave
##               went grey-green once the camera was high enough for the 0.4 m cascade to
##               reach the grass). The black skin swallows it. Never seen, no shadows.
##   Frames      StaticBody3D: the frames standing in its passages (CaveFrame)
##   Stones      StaticBody3D: the CaveStones' loose stones dropped onto the floor (rock
##               meshes, collision for the bigger ones)
##   Navigation  NavigationRegion3D, a navmesh for the cube creature over the rock, the
##               ground near it and the ruin pieces (which stay in the cave scene); its
##               children ClimbN are goblins' climb links up rock faces (CaveClimbLinks)
## The bake's numbers are saved as metadata "bake" on the scene's root and returned.

const GRASS: StandardMaterial3D = preload("res://addons/cave_editor/materials/grass.tres")
const ROCK: StandardMaterial3D = preload("res://addons/cave_editor/materials/rock.tres")
## Vertices count as open surface (may be grass) from this far below y = 0, fully from
## the second.
const OPEN_DEPTH := Vector2(1.5, 0.3)
## Sealed air pockets up to this size (cubic metres) are filled with rock.
const POCKET_VOLUME: float = 4.0
## A triangle whose sides' cross product is no longer than this, squared, has no area. The
## engine's own limit is 1e-12.
const NO_AREA: float = 1e-11
## Navmesh reaches this far onto the flat ground round the baked area.
const NAV_GROUND: float = 20.0
## Steps the navmesh climbs. Where a tunnel's floor lies on a chamber's, the smooth union
## of the two leaves a groove a quarter of the blend deep (CaveField.smooth_min). The
## player walks it, but at the default 0.25 m the voxelised navmesh can break at its edge.
const NAV_MAX_CLIMB: float = 0.5
## ImporterMesh.generate_lods' normal angles (degrees), as the importer uses them.
const SIMPLIFY_NORMAL_MERGE: float = 25.0
const SIMPLIFY_NORMAL_SPLIT: float = 60.0
## The slabs and the block under the baked area go this far below its bottom.
const SLAB_BELOW: float = 4.0
## SHARP rock (CaveRock.Style): shapes blend at most this much and blocks' corners are
## rounded at most this much.
const SHARP_BLEND: float = 0.3
const SHARP_CORNER: float = 0.15
## The black skin inside the rock lies this deep under its surfaces (rock is at least
## 2 m thick, so there is room). It only has to be there, not to be exact: it is meshed
## from every DARK_STRIDE-th grid point and simplified to this error, a few times fewer
## triangles than the rock has.
const DARK_DEPTH: float = 1.0
const DARK_STRIDE: int = 2
const DARK_ERROR: float = 0.4
## The coarse skin cuts corners on sharp rock edges (the crest of a cliff): its vertices
## are pushed at least this deep into the rock (keep_inside), or they show through.
const DARK_MIN: float = 0.6
## Its faces lie at least this deep everywhere, cut smaller so many times over for it (tuck_in). More than
## CaveRock.mesh_error: the wall that is drawn lies as much as that deeper than the field has it.
const DARK_LEAST: float = 0.4
## No field grows faster than this (metres a metre): what is so many times as deep by it is deep enough.
const STEEPEST: float = 5.0
const DARK_CUTS: int = 7
## Crisp shapes (CaveChamber.crisp) are meshed with sharp edges (DualContouring); their
## faces meeting at more than this angle get split normals, a hard edge in the light.
const CREASE: float = deg_to_rad(35.0)
## What was built (CaveForm) is simplified no further than this off, in metres, whatever the rock is.
const BUILT_ERROR: float = 0.02
## A triangle of what was built that is no higher than this over its longest side is turned into better ones.
const SLIVER: float = 0.03


## Returns {seconds: {field, mesh, walls, nav, total}, points, vertices, triangles,
## thin_walls: Array[Dictionary] (see CaveWallCheck), sealed_air and floating_rock
## (CaveField.islands), path}.
static func bake(rock: CaveRock) -> Dictionary:
	var started: int = Time.get_ticks_usec()
	var seconds: Dictionary = {}
	var lap: int = started
	var frames: Array[Array] = CaveFrame.all(rock)
	var shapes: Array = rock.shapes()
	var as_set: Array = sharpen(rock, shapes)
	var noise: FastNoiseLite = CaveField.make_noise(rock.noise_seed, rock.noise_wavelength, rock.style)
	var field: CaveField = CaveField.sample(shapes, rock.cell_size, noise, CaveField.noise_amplitude(rock.style))
	field.starts = rock.starts()
	var loose: int = CaveLoose.drop(field)
	var pockets: int = field.fill_pockets(POCKET_VOLUME)
	lap = _lap(seconds, "field", lap)
	var crisp: bool = shapes.any(func(entry: Array) -> bool: return (entry[0] as Object).get("crisp") == true)
	var surface: Dictionary = DualContouring.build(field, shapes, noise, CaveField.noise_amplitude(rock.style)) \
			if crisp else SurfaceNets.build(field)
	unsharpen(as_set)
	lap = _lap(seconds, "mesh", lap)
	var thin: Array[Dictionary] = CaveWallCheck.find_thin_rock(field, rock.min_wall)
	var islands: Dictionary = field.islands()
	lap = _lap(seconds, "walls", lap)

	var sampled: int = (surface["indices"] as PackedInt32Array).size() / 3
	surface = simplify(surface, rock.mesh_error)
	if rock.style == CaveRock.Style.GRANITE:
		surface = _flat(surface)
	elif crisp:
		surface = DualContouring.crease(surface, CREASE)
	lap = _lap(seconds, "simplify", lap)
	var dark: Dictionary = _simplify(SurfaceNets.build(_deeper(field, DARK_DEPTH, DARK_STRIDE)), DARK_ERROR)
	var tucked: Vector2i = tuck_in(dark, field)
	lap = _lap(seconds, "dark", lap)
	var vertices: PackedVector3Array = surface["vertices"]
	var normals: PackedVector3Array = surface["normals"]
	var indices: PackedInt32Array = surface["indices"]
	var region: AABB = field.region()
	var root := Node3D.new()
	root.name = "Baked"

	var body := StaticBody3D.new()  # layer world (1), detects nothing
	body.name = "Rock"
	body.collision_mask = 0
	var mesh_instance := MeshInstance3D.new()
	mesh_instance.name = "Mesh"
	var material: ShaderMaterial = _material()
	CaveDressing.give_all(material, rock)
	mesh_instance.mesh = _mesh(vertices, normals, indices, material, Callable(), crusts_of(shapes), CaveDressing.of(shapes),
			noise, CaveField.noise_amplitude(rock.style))
	# Shadows from both sides: a roof's faces look down, away from the sun, and deep down
	# the grass over the cave is not loaded to shade it.
	mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
	body.add_child(mesh_instance)
	var faces: PackedVector3Array = add_collision(body, vertices, indices)
	root.add_child(body)

	var ground := StaticBody3D.new()  # layer world (1), detects nothing
	ground.name = "Ground"
	ground.collision_mask = 0
	var ground_faces := PackedVector3Array()
	var bottom: float = region.position.y
	for slab: Rect2 in _slabs(region, rock.ground_extent):
		_add_box(ground, slab, bottom - SLAB_BELOW, 0.0, material)
		var near: Rect2 = slab.intersection(Rect2(region.position.x, region.position.z,
				region.size.x, region.size.z).grow(NAV_GROUND))
		if near.has_area():
			var a := Vector3(near.position.x, 0, near.position.y)
			var b := Vector3(near.end.x, 0, near.position.y)
			var c := Vector3(near.end.x, 0, near.end.y)
			var d := Vector3(near.position.x, 0, near.end.y)
			ground_faces.append_array([a, b, c, a, c, d])
	_add_box(ground, Rect2(region.position.x, region.position.z, region.size.x, region.size.z),
			bottom - SLAB_BELOW, bottom, material)
	root.add_child(ground)

	var black := StandardMaterial3D.new()
	black.albedo_color = Color.BLACK
	black.cull_mode = BaseMaterial3D.CULL_DISABLED
	var dark_arrays: Array = []
	dark_arrays.resize(Mesh.ARRAY_MAX)
	dark_arrays[Mesh.ARRAY_VERTEX] = dark["vertices"]
	dark_arrays[Mesh.ARRAY_NORMAL] = dark["normals"]
	dark_arrays[Mesh.ARRAY_INDEX] = dark["indices"]
	var dark_mesh := ArrayMesh.new()
	dark_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, dark_arrays)
	dark_mesh.surface_set_material(0, black)
	var dark_instance := MeshInstance3D.new()
	dark_instance.name = "Dark"
	dark_instance.mesh = dark_mesh
	dark_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(dark_instance)
	# The same inside the slabs and the block: boxes DARK_DEPTH smaller all round.
	var hollows: Array[AABB] = [AABB(Vector3(region.position.x, bottom - SLAB_BELOW, region.position.z),
			Vector3(region.size.x, SLAB_BELOW, region.size.z))]
	for slab: Rect2 in _slabs(region, rock.ground_extent):
		hollows.append(AABB(Vector3(slab.position.x, bottom - SLAB_BELOW, slab.position.y),
				Vector3(slab.size.x, SLAB_BELOW - bottom, slab.size.y)))
	for hollow: AABB in hollows:
		var inside: AABB = hollow.grow(-DARK_DEPTH)
		if not inside.has_volume():
			continue
		var box := BoxMesh.new()
		box.size = inside.size
		box.material = black
		var dark_box := MeshInstance3D.new()
		dark_box.mesh = box
		dark_box.position = inside.get_center()
		dark_box.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		dark_instance.add_child(dark_box)

	var lamps: Array[Dictionary] = []  # what lights it, for CaveBounce
	var crystals: Array[Node3D] = []
	var fit: CaveCrystalFit = null
	var others: Array[Array] = []
	for node: Node in rock.find_children("*", "CaveCrystal", true, false):
		var crystal := node as CaveCrystal
		var landed: Array = CaveCrystal.land(rock._to_cave(crystal), faces)
		if landed.is_empty():
			push_warning("[cave bake] %s: no rock near %s" % [rock.name, crystal.name])
		else:
			if fit == null:
				fit = CaveCrystalFit.of(faces)
			var stands: Transform3D = CaveCrystal.stood(landed[0], landed[1])
			var room_for: Array[Dictionary] = fit.left(CaveCrystal.crystals(crystal.size, crystal.look_seed, crystal.form), stands)
			CaveCrystalFit.say(rock, crystal, fit.warnings(rock, crystal, room_for, stands, others))
			others.append([landed[0], crystal.size])
			var grown: Node3D = crystal.grown(landed[0], landed[1], room_for)
			root.add_child(grown)
			crystals.append(grown)
			lamps.append_array(CaveCrystal.lamps_of(grown))
	var waters: Array[CaveLiquid] = []
	for node: Node in rock.find_children("*", "CaveWater", true, false):
		var water: CaveLiquid = (node as CaveWater).filled(rock._to_cave(node), faces)
		if water != null:
			root.add_child(water)
			waters.append(water)
	CaveRiver.join(waters)
	var steam: CaveSteam = CaveSteam.rise_from(waters)
	if steam != null:
		root.add_child(steam)
	var stone_faces: PackedVector3Array = _stones(rock, field, material, root)
	stone_faces.append_array(CaveFrame.put(frames, root, material))
	if not crystals.is_empty():
		var all_rock := TriangleMesh.new()
		all_rock.create_from_faces(faces + stone_faces)
		for grown: Node3D in crystals:
			CaveCrystal.shade(grown, [all_rock])
	var sky: CaveSky = CaveSky.of(field.origin, field.cell, field.size,
			func(lo: Vector3i, hi: Vector3i) -> PackedByteArray: return CaveSky.mask_of(field, lo, hi))
	root.add_child(CaveDaylight.from_sky(sky))
	root.add_child(CaveEarth.of(sky))
	lamps.append_array(CaveLava.lamps_of(waters))
	var bounce: CaveBounce = CaveBounceBaker.of(sky, lamps, func(at: Vector3) -> bool: return CaveLava.hides(waters, at))
	if bounce != null:
		root.add_child(bounce)
	var skylights: CaveSkylights = CaveSkylights.find(sky, rock.ground)
	if skylights != null:
		root.add_child(skylights)

	var source := NavigationMeshSourceGeometryData3D.new()
	source.add_faces(ShallowNavmesh.cut_beds(faces, waters), Transform3D.IDENTITY)
	source.add_faces(ground_faces, Transform3D.IDENTITY)
	if not stone_faces.is_empty():
		source.add_faces(stone_faces, Transform3D.IDENTITY)
	# Ruin pieces are not baked (they build themselves from their settings), but creatures
	# must walk round them and up their stairs.
	for entry: Array in rock.ruins():
		source.add_faces((entry[0] as RuinPiece).collision_faces(entry[1]), Transform3D.IDENTITY)
	var navmesh := NavigationMesh.new()
	navmesh.agent_radius = CaveSettings.of(CaveSettings.WALKER_RADIUS)
	navmesh.agent_height = CaveSettings.of(CaveSettings.WALKER_HEIGHT)
	navmesh.agent_max_climb = NAV_MAX_CLIMB
	navmesh.detail_sample_distance = 2.0
	navmesh.detail_sample_max_error = 0.25
	var nav_box: AABB = region.grow(NAV_GROUND)
	nav_box.position.y = region.position.y - 1.0
	nav_box.size.y = region.size.y + 2.0
	navmesh.filter_baking_aabb = nav_box
	NavigationServer3D.bake_from_source_geometry_data(navmesh, source)
	var navigation := NavigationRegion3D.new()
	navigation.name = "Navigation"
	navigation.navigation_mesh = navmesh
	root.add_child(navigation)
	var climbs: Array[Dictionary] = CaveClimbLinks.find(navmesh, field)
	CaveClimbLinks.add_links(navigation, climbs)
	lap = _lap(seconds, "nav", lap)

	var path: String = rock.baked_path()
	var stats: Dictionary = {
		"path": path,
		"points": field.values.size(),
		"vertices": vertices.size(),
		"triangles": indices.size() / 3,
		"dark_triangles": (dark["indices"] as PackedInt32Array).size() / 3, "dark_cut": tucked.x, "dark_left_out": tucked.y,
		"sampled_triangles": sampled,
		"nav_polygons": navmesh.get_polygon_count(),
		"climb_links": climbs.size(),
		"thin_walls": thin,
		"min_wall": rock.min_wall,
		"pockets_filled": pockets, "loose_dropped": loose,
		"sealed_air": islands["sealed_air"],
		"floating_rock": islands["floating_rock"],
		"region": region,
		"stones": root.get_meta(&"stones"),
	}
	_own(root, root)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	seconds["total"] = (Time.get_ticks_usec() - started) / 1e6
	stats["seconds"] = seconds
	root.set_meta(&"bake", stats)
	var packed := PackedScene.new()
	packed.pack(root)
	var err: Error = ResourceSaver.save(packed, path)
	root.free()
	if err != OK:
		push_error("CaveBaker: could not save %s (%s)" % [path, error_string(err)])
	print(summary(rock.name, stats))
	return stats


## The rock of a CaveRock as the bake samples it, sealed pockets filled (CaveViews uses
## it to draw the cave without baking it).
static func sample(rock: CaveRock) -> CaveField:
	var shapes: Array = rock.shapes()
	var as_set: Array = sharpen(rock, shapes)
	var noise: FastNoiseLite = CaveField.make_noise(rock.noise_seed, rock.noise_wavelength, rock.style)
	var field: CaveField = CaveField.sample(shapes, rock.cell_size, noise, CaveField.noise_amplitude(rock.style))
	field.starts = rock.starts()
	field.fill_pockets(POCKET_VOLUME)
	unsharpen(as_set)
	return field


## SHARP rock: every shape is meshed as if crisp, with its joints nearly unblended and its
## corners nearly square. Set for one bake only (the scene's shapes are the same in every
## style): returns what was there, for unsharpen() to put back. Nothing for other styles.
static func sharpen(rock: CaveRock, shapes: Array) -> Array:
	var as_set: Array = []
	if rock.style != CaveRock.Style.SHARP:
		return as_set
	for entry: Array in shapes:
		var shape: Object = entry[0]
		as_set.append([shape, shape.get("crisp"), shape.get("blend"), shape.get("corner")])
		if shape is CaveChamber:
			shape.set("crisp", true)
			shape.set("corner", minf(shape.get("corner"), SHARP_CORNER))
		shape.set("blend", minf(shape.get("blend"), SHARP_BLEND))
	return as_set


static func unsharpen(as_set: Array) -> void:
	for entry: Array in as_set:
		var shape: Object = entry[0]
		if shape is CaveChamber:
			shape.set("crisp", entry[1])
			shape.set("corner", entry[3])
		shape.set("blend", entry[2])


## One line for the log, plus a line per thin wall.
static func summary(cave_name: String, stats: Dictionary) -> String:
	var seconds: Dictionary = stats["seconds"]
	var thin: Array = stats["thin_walls"]
	var line: String = "[cave bake] %s: %.1f s (field %.1f, mesh %.1f, simplify %.1f, dark %.1f, walls %.1f, nav %.1f), %d grid points, %d vertices, %d triangles (%d sampled, %d dark), %d nav polygons, %d pockets filled, walls %s" % [
		cave_name, seconds["total"], seconds["field"], seconds["mesh"], seconds.get("simplify", 0.0), seconds.get("dark", 0.0), seconds["walls"], seconds["nav"],
		stats["points"], stats["vertices"], stats["triangles"], stats.get("sampled_triangles", stats["triangles"]), stats.get("dark_triangles", 0),
		stats["nav_polygons"], stats.get("pockets_filled", 0),
		"ok" if thin.is_empty() else "%d too thin" % thin.size() if CaveWallCheck.fails(thin, stats.get("min_wall", 2.0))
				else "ok but for %d thin place(s)" % thin.size()]
	if stats.get("loose_dropped", 0) > 0:
		line += ", %d loose piece(s) of rock taken out" % stats["loose_dropped"]
	if stats.get("climb_links", 0) > 0:
		line += ", %d climb links" % stats["climb_links"]
	if stats.get("dark_cut", 0) > 0:
		line += ", %d faces of the dark skin cut to stay in the rock, %d left out" % [stats["dark_cut"], stats["dark_left_out"]]
	var stones: Dictionary = stats.get("stones", {})
	if stones.get("asked", 0) > 0:
		line += ", %d of %d stones landed" % [stones["placed"], stones["asked"]]
	for kind: String in ["sealed_air", "floating_rock"]:
		var pieces: Array = stats.get(kind, [])
		if pieces.is_empty():
			continue
		var volume: float = 0.0
		for piece: Dictionary in pieces:
			volume += piece["volume"]
		var biggest: Dictionary = pieces[0]
		var at: Vector3 = biggest["at"]
		line += "\n[cave bake]   %s: %d piece(s), %.0f m3, largest %.0f m3 at (%.1f, %.1f, %.1f)" % [
				kind.replace("_", " "), pieces.size(), volume, biggest["volume"], at.x, at.y, at.z]
	for wall: Dictionary in thin:
		var p: Vector3 = wall["position"]
		line += "\n[cave bake]   thin rock %.2f m at (%.1f, %.1f, %.1f)" % [wall["thickness"], p.x, p.y, p.z]
	return line


## Pushes the dark skin's vertices that lie less than DARK_MIN inside the rock (the fine
## field, its values about the depth into rock) in along the field's gradient: the coarse
## skin, simplified, cuts the corners of sharp rock edges and pokes through them. The
## field's values at a point are the same in every part, so a vertex moves the same in
## every cube.
static func keep_inside(vertices: PackedVector3Array, field: CaveField) -> void:
	for n: int in vertices.size():
		var v: Vector3 = vertices[n]
		for attempt: int in 4:
			var value: float = value_inside(field, v)
			if value >= DARK_MIN * STEEPEST:
				break
			var gradient: Vector3 = _gradient_inside(field, v)
			var least: float = DARK_MIN * maxf(gradient.length(), 1.0)
			if value >= least or gradient.length() < 1e-4:
				break
			v += gradient.normalized() * (least - value) / gradient.length()
		vertices[n] = v


## How fast the field grows at p, and which way (a metre a metre in most places; several where shapes meet
## badly, and there a value says little of how many metres of rock there are). On the grid's side the samples
## beyond are clamped back onto it: nothing is pushed across it.
static func _gradient_inside(field: CaveField, p: Vector3) -> Vector3:
	var h: float = field.cell
	return Vector3(value_inside(field, p + Vector3(h, 0, 0)) - value_inside(field, p - Vector3(h, 0, 0)),
			value_inside(field, p + Vector3(0, h, 0)) - value_inside(field, p - Vector3(0, h, 0)),
			value_inside(field, p + Vector3(0, 0, h)) - value_inside(field, p - Vector3(0, 0, h))) / (2.0 * h)


## The field at p, p clamped into its grid (on a side, the field there; value_at gives the
## flat default outside).
static func value_inside(field: CaveField, p: Vector3) -> float:
	var top: Vector3 = field.origin + Vector3(field.size - Vector3i.ONE) * field.cell - Vector3.ONE * 1e-4
	return field.value_at(p.clamp(field.origin, top))


## Makes the dark skin lie inside the rock all over (what _simplify gives, changed in place), its corners
## first (keep_inside). The faces between them came out of a wall where it bends: such a face is cut along its edges,
## its neighbours with it so that nothing opens, and the new corners are pushed in too. What is less than half as deep
## after DARK_CUTS goes. Returns how many faces were cut and how many went.
static func tuck_in(skin: Dictionary, field: CaveField) -> Vector2i:
	var vertices: PackedVector3Array = skin["vertices"]
	keep_inside(vertices, field)
	var normals: PackedVector3Array = skin["normals"]
	var indices: PackedInt32Array = skin["indices"]
	var fine: Dictionary[Vector3i, bool] = {}  # the faces looked at before
	var out := PackedInt32Array()
	var cut: int = 0
	for turn: int in DARK_CUTS + 1:
		out.clear()
		for t: int in range(0, indices.size(), 3):
			var face := Vector3i(indices[t], indices[t + 1], indices[t + 2])
			if turn > 0 and fine.has(face):
				continue
			var steep: float = clampf(_gradient_inside(field, (vertices[face.x] + vertices[face.y] + vertices[face.z]) / 3.0).length(), 1.0, STEEPEST)
			if _comes_out(field, vertices[face.x], vertices[face.y], vertices[face.z], DARK_LEAST * steep * (0.5 if turn == DARK_CUTS else 1.0)):
				out.append(t)
			else:
				fine[face] = true
		if out.is_empty() or turn == DARK_CUTS:
			break
		cut += out.size()
		var middles: Dictionary[Vector2i, int] = {}  # by an edge's two corners, the lower first
		var added := PackedVector3Array()
		for t: int in out:
			for side: int in 3:
				var a: int = indices[t + side]
				var b: int = indices[t + (side + 1) % 3]
				var edge := Vector2i(mini(a, b), maxi(a, b))
				if not middles.has(edge):
					middles[edge] = vertices.size() + added.size()
					added.append((vertices[a] + vertices[b]) * 0.5)
					normals.append((normals[a] + normals[b]).normalized())
		keep_inside(added, field)
		vertices.append_array(added)
		var parts := PackedInt32Array()
		for t: int in range(0, indices.size(), 3):
			_cut(parts, indices[t], indices[t + 1], indices[t + 2], middles)
		indices = parts
	for n: int in range(out.size() - 1, -1, -1):
		for corner: int in 3:
			indices.remove_at(out[n])
	skin["vertices"] = vertices
	skin["normals"] = normals
	skin["indices"] = indices
	return Vector2i(cut, out.size())


## A face into the two, three or four its cut edges make of it, or as it is.
static func _cut(into: PackedInt32Array, a: int, b: int, c: int, middles: Dictionary[Vector2i, int]) -> void:
	for side: int in 3:
		var middle: int = middles.get(Vector2i(mini(a, b), maxi(a, b)), -1)
		if middle >= 0:
			# In two by this edge; each half by the edges it still has whole.
			_cut(into, a, middle, c, middles)
			_cut(into, middle, b, c, middles)
			return
		var first: int = a
		a = b
		b = c
		c = first
	into.append(a)
	into.append(b)
	into.append(c)


## Whether the field is less than `least` anywhere on a face of the skin: by its middle, as the field changes
## by no more than about two metres a metre, else by its four quarters.
static func _comes_out(field: CaveField, a: Vector3, b: Vector3, c: Vector3, least: float) -> bool:
	var middle: Vector3 = (a + b + c) / 3.0
	var wide: float = sqrt(maxf(middle.distance_squared_to(a), maxf(middle.distance_squared_to(b), middle.distance_squared_to(c))))
	var inside: float = value_inside(field, middle)
	if inside < least:
		return true
	if inside - wide * 2.0 > least or wide < field.cell * 0.4:
		return false
	var ab: Vector3 = (a + b) * 0.5
	var bc: Vector3 = (b + c) * 0.5
	var ca: Vector3 = (c + a) * 0.5
	return _comes_out(field, ab, bc, ca, least) or _comes_out(field, a, ab, ca, least) or _comes_out(field, ab, b, bc, least) or _comes_out(field, ca, bc, c, least)


## The field with every value lowered by depth (its surface lies that deep in the rock),
## on a grid of every stride-th point.
static func _deeper(field: CaveField, depth: float, stride: int = 1) -> CaveField:
	var deeper := CaveField.new()
	deeper.origin = field.origin
	deeper.cell = field.cell * stride
	deeper.size = Vector3i((field.size.x - 1) / stride, (field.size.y - 1) / stride, (field.size.z - 1) / stride) + Vector3i.ONE
	deeper.values.resize(deeper.size.x * deeper.size.y * deeper.size.z)
	for k: int in deeper.size.z:
		for j: int in deeper.size.y:
			for i: int in deeper.size.x:
				deeper.values[deeper.index(i, j, k)] = field.values[field.index(i * stride, j * stride, k * stride)] - depth
	return deeper


static func _lap(seconds: Dictionary, label: String, since: int) -> int:
	var now: int = Time.get_ticks_usec()
	seconds[label] = (now - since) / 1e6
	return now


## _simplify() of a cave's rock: what was built (CaveForm) on its own, to BUILT_ERROR, so that its edges
## stay straight. The simplifier leaves a surface's open edge where it is, so the two still meet.
static func simplify(surface: Dictionary, max_error: float) -> Dictionary:
	var crisp: PackedByteArray = surface.get("crisp", PackedByteArray())
	if not crisp.has(2) or max_error <= BUILT_ERROR:
		return _simplify(surface, max_error)
	var indices: PackedInt32Array = surface["indices"]
	var built := PackedInt32Array()
	var rest := PackedInt32Array()
	for t: int in range(0, indices.size(), 3):
		if crisp[indices[t]] == 2 or crisp[indices[t + 1]] == 2 or crisp[indices[t + 2]] == 2:
			built.append_array(indices.slice(t, t + 3))
		else:
			rest.append_array(indices.slice(t, t + 3))
	var whole: Dictionary = surface.duplicate()
	whole["indices"] = rest
	whole = _simplify(whole, max_error)
	var part: Dictionary = surface.duplicate()
	part["indices"] = built
	part = _simplify(part, BUILT_ERROR)
	unsliver(part)
	if rest.is_empty():
		return part
	var before: int = (whole["vertices"] as PackedVector3Array).size()
	var joined := PackedInt32Array(whole["indices"])
	for index: int in part["indices"] as PackedInt32Array:
		joined.append(index + before)
	return {"vertices": (whole["vertices"] as PackedVector3Array) + (part["vertices"] as PackedVector3Array),
			"normals": (whole["normals"] as PackedVector3Array) + (part["normals"] as PackedVector3Array),
			"indices": joined, "crisp": (whole["crisp"] as PackedByteArray) + (part["crisp"] as PackedByteArray)}


## Turns the longest side of triangles that are next to nothing high (SLIVER) over to the other two corners of it
## and its neighbour, in place. They face any way, and showed as thin dark lines across walls and floors that
## are flat. Sides at the surface's open edge stay.
static func unsliver(surface: Dictionary) -> int:
	var vertices: PackedVector3Array = surface["vertices"]
	var indices: PackedInt32Array = surface["indices"]
	var turned: int = 0
	for turn: int in 4:
		var thin: Array[Vector2] = []  # [how high, which]
		var beside: Dictionary[Vector2i, int] = {}  # by a side as its triangle goes round it
		for t: int in range(0, indices.size(), 3):
			for side: int in 3:
				beside[Vector2i(indices[t + side], indices[t + (side + 1) % 3])] = t
			var high: float = _high(vertices[indices[t]], vertices[indices[t + 1]], vertices[indices[t + 2]])
			if high < SLIVER:
				thin.append(Vector2(high, t))
		thin.sort()
		var done: Dictionary[int, bool] = {}
		for one: Vector2 in thin:
			var t: int = int(one.y)
			var side: int = 0
			for n: int in [1, 2]:
				if vertices[indices[t + n]].distance_squared_to(vertices[indices[t + (n + 1) % 3]]) \
						> vertices[indices[t + side]].distance_squared_to(vertices[indices[t + (side + 1) % 3]]):
					side = n
			var a: int = indices[t + side]
			var b: int = indices[t + (side + 1) % 3]
			var top: int = indices[t + (side + 2) % 3]
			var other: int = beside.get(Vector2i(b, a), -1)
			if other < 0 or done.has(t) or done.has(other):
				continue
			var far: int = indices[other]
			for n: int in 3:
				if indices[other + n] != a and indices[other + n] != b:
					far = indices[other + n]
			if beside.has(Vector2i(top, far)) or beside.has(Vector2i(far, top)):
				continue
			var facing: Vector3 = (vertices[far] - vertices[b]).cross(vertices[a] - vertices[b]).normalized()
			var first: Vector3 = (vertices[top] - vertices[a]).cross(vertices[far] - vertices[a]).normalized()
			var second: Vector3 = (vertices[b] - vertices[top]).cross(vertices[far] - vertices[top]).normalized()
			if minf(first.dot(facing), second.dot(facing)) < 0.9 or minf(_high(vertices[a], vertices[far], vertices[top]),
					_high(vertices[top], vertices[far], vertices[b])) <= one.x * 1.5:
				continue
			for n: int in 3:
				indices[t + n] = [a, far, top][n]
				indices[other + n] = [top, far, b][n]
			done[t] = true
			done[other] = true
			turned += 1
		if done.is_empty():
			break
	surface["indices"] = indices
	return turned


## A triangle's height over its longest side.
static func _high(a: Vector3, b: Vector3, c: Vector3) -> float:
	return (b - a).cross(c - a).length() / maxf(sqrt(maxf(a.distance_squared_to(b), maxf(b.distance_squared_to(c), c.distance_squared_to(a)))), 1e-6)


## The surface simplified (Godot's mesh LOD generator, meshoptimizer) to the coarsest
## level whose error stays within max_error metres, without the vertices it no longer
## uses. Simplifying keeps the mesh's edges where they are, so the rock stays closed; it
## drops the many small triangles of flat ground and smooth walls. Collision and the
## navmesh are made from the simplified mesh too. A per-vertex "crisp" array (see
## DualContouring) is carried along.
static func _simplify(surface: Dictionary, max_error: float) -> Dictionary:
	if max_error <= 0.0 or (surface["indices"] as PackedInt32Array).is_empty():
		return surface
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = surface["vertices"]
	arrays[Mesh.ARRAY_NORMAL] = surface["normals"]
	arrays[Mesh.ARRAY_INDEX] = surface["indices"]
	var importer := ImporterMesh.new()
	importer.add_surface(Mesh.PRIMITIVE_TRIANGLES, arrays)
	importer.generate_lods(SIMPLIFY_NORMAL_MERGE, SIMPLIFY_NORMAL_SPLIT, [])
	var chosen: PackedInt32Array = surface["indices"]
	for lod: int in importer.get_surface_lod_count(0):
		if importer.get_surface_lod_size(0, lod) > max_error:
			break
		chosen = importer.get_surface_lod_indices(0, lod)
	var old_vertices: PackedVector3Array = surface["vertices"]
	var old_normals: PackedVector3Array = surface["normals"]
	var remap := PackedInt32Array()
	remap.resize(old_vertices.size())
	remap.fill(-1)
	var old_crisp: PackedByteArray = surface.get("crisp", PackedByteArray())
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var crisp := PackedByteArray()
	var indices := PackedInt32Array()
	indices.resize(chosen.size())
	for n: int in chosen.size():
		var v: int = chosen[n]
		if remap[v] < 0:
			remap[v] = vertices.size()
			vertices.append(old_vertices[v])
			normals.append(old_normals[v])
			if not old_crisp.is_empty():
				crisp.append(old_crisp[v])
		indices[n] = remap[v]
	var result: Dictionary = {"vertices": vertices, "normals": normals, "indices": indices}
	if not old_crisp.is_empty():
		result["crisp"] = crisp
	return result


## Every triangle its own three vertices, with its face's normal: flat facets.
static func _flat(surface: Dictionary) -> Dictionary:
	var old: PackedVector3Array = surface["vertices"]
	var old_indices: PackedInt32Array = surface["indices"]
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	vertices.resize(old_indices.size())
	normals.resize(old_indices.size())
	indices.resize(old_indices.size())
	for t: int in range(0, old_indices.size(), 3):
		var a: Vector3 = old[old_indices[t]]
		var b: Vector3 = old[old_indices[t + 1]]
		var c: Vector3 = old[old_indices[t + 2]]
		# Clockwise seen from the air (Godot's front face), so this points into the air.
		var normal: Vector3 = (c - a).cross(b - a).normalized()
		for n: int in 3:
			vertices[t + n] = old[old_indices[t + n]]
			normals[t + n] = normal
			indices[t + n] = t + n
	return {"vertices": vertices, "normals": normals, "indices": indices}


## One surface; the vertex colour marks the open surface for the shader: near the ground
## (y = 0, or the ground's height, CaveRock.ground) in red, and cooled lava (crusts_of) by an alpha
## less than 1. With a wardrobe, a surface more for each set of materials in it (CaveDressing.mesh).
static func _mesh(vertices: PackedVector3Array, normals: PackedVector3Array, indices: PackedInt32Array,
		material: Material, ground: Callable = Callable(), crusts: Array[CaveRoom] = [], wardrobe: CaveDressing.Wardrobe = null,
		noise: FastNoiseLite = null, amplitude: float = 1.0) -> ArrayMesh:
	var colors := PackedColorArray()
	colors.resize(vertices.size())
	for v: int in vertices.size():
		var p: Vector3 = vertices[v]
		var depth: float = p.y - (ground.call(p.x, p.z) as float) if ground.is_valid() else p.y
		var open: float = smoothstep(-OPEN_DEPTH.x, -OPEN_DEPTH.y, depth)
		colors[v] = Color(open, 0.0, 0.0)
		for crust: CaveRoom in crusts:
			colors[v].a = minf(colors[v].a, 1.0 - crust.crust_at(p))
	if wardrobe != null:
		return CaveDressing.mesh(vertices, normals, indices, colors, wardrobe, material as ShaderMaterial, noise, amplitude, ground)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, material)
	return mesh


## The shapes that are cooled lava (CaveRoom.crust).
static func crusts_of(shapes: Array) -> Array[CaveRoom]:
	var found: Array[CaveRoom] = []
	for entry: Array in shapes:
		if entry[0] is CaveRoom and (entry[0] as CaveRoom).fill and (entry[0] as CaveRoom).crust:
			found.append(entry[0])
	return found


## The rock shader with the placeholder colours. The ground slabs use it too (a box has
## no vertex colours, which reads as white: open surface), so they shade like the
## baked ground they meet.
static func _material() -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = load(CaveSettings.of(CaveSettings.ROCK_SHADER))
	material.set_shader_parameter("rock_color", ROCK.albedo_color)
	material.set_shader_parameter("grass_color", GRASS.albedo_color)
	return material


## Four rectangles (x, z) round the region's footprint, out to extent: north and south
## full width, east and west between them.
static func _slabs(region: AABB, extent: float) -> Array[Rect2]:
	var x0: float = region.position.x
	var x1: float = region.end.x
	var z0: float = region.position.z
	var z1: float = region.end.z
	return [
		Rect2(x0 - extent, z0 - extent, x1 - x0 + 2.0 * extent, extent),
		Rect2(x0 - extent, z1, x1 - x0 + 2.0 * extent, extent),
		Rect2(x0 - extent, z0, extent, z1 - z0),
		Rect2(x1, z0, extent, z1 - z0),
	]


## A box over rect (x, z) from y_from up to y_to.
static func _add_box(body: StaticBody3D, rect: Rect2, y_from: float, y_to: float, material: Material) -> void:
	var size := Vector3(rect.size.x, y_to - y_from, rect.size.y)
	var center := Vector3(rect.get_center().x, (y_from + y_to) * 0.5, rect.get_center().y)
	var box := BoxMesh.new()
	box.size = size
	box.material = material
	var view := MeshInstance3D.new()
	view.mesh = box
	view.position = center
	body.add_child(view)
	var shape := BoxShape3D.new()
	shape.size = size
	var collision := CollisionShape3D.new()
	collision.shape = shape
	collision.position = center
	body.add_child(collision)


## The CaveStones' stones dropped onto the floor: a StaticBody3D "Stones" (layer world)
## under root with a MultiMesh per rock variant and collision for the bigger stones.
## Returns the colliding stones' triangles, for the navmesh. How many were asked for and
## how many landed go in root's "stones" metadata (the bake stats).
static func _stones(rock: CaveRock, field: CaveField, material: Material, root: Node3D) -> PackedVector3Array:
	var placed: Array[Dictionary] = []
	var asked: int = 0
	for node: Node in rock.find_children("*", "CaveStones", true, false):
		var stones := node as CaveStones
		asked += stones.stones.size()
		placed.append_array(stones.placed(rock._to_cave(stones), field))
	var faces := PackedVector3Array()
	root.set_meta(&"stones", {"asked": asked, "placed": placed.size()})
	if placed.is_empty():
		return faces
	var body := StaticBody3D.new()  # layer world (1), detects nothing
	body.name = "Stones"
	body.collision_mask = 0
	var meshes: Array[ArrayMesh] = CaveStones.rock_meshes(material)
	for variant: int in meshes.size():
		var mine: Array[Dictionary] = placed.filter(func(s: Dictionary) -> bool: return s["variant"] == variant)
		if mine.is_empty():
			continue
		var multimesh := MultiMesh.new()
		multimesh.transform_format = MultiMesh.TRANSFORM_3D
		multimesh.mesh = meshes[variant]
		multimesh.instance_count = mine.size()
		var variant_faces: PackedVector3Array = CaveStones.faces_of(meshes[variant])
		for n: int in mine.size():
			var at: Transform3D = mine[n]["transform"]
			multimesh.set_instance_transform(n, at)
			if (mine[n]["size"] as float) >= CaveStones.COLLIDE_SIZE:
				for corner: Vector3 in variant_faces:
					faces.append(at * corner)
		var view := MultiMeshInstance3D.new()
		view.name = "Variant%d" % variant
		view.multimesh = multimesh
		body.add_child(view)
	if not faces.is_empty():
		var shape := ConcavePolygonShape3D.new()
		shape.set_faces(faces)
		var collision := CollisionShape3D.new()
		collision.name = "Collision"
		collision.shape = shape
		body.add_child(collision)
	root.add_child(body)
	return faces


## Gives a mesh's body its shape, without the triangles that have no area (three points in a
## line, where the simplifier left them at a cube's side). The engine leaves those out itself,
## but a shape of nothing else is an error: such a body gets none. Returns the shape's faces.
static func add_collision(body: StaticBody3D, vertices: PackedVector3Array, indices: PackedInt32Array) -> PackedVector3Array:
	var faces := PackedVector3Array()
	for t: int in range(0, indices.size(), 3):
		var a: Vector3 = vertices[indices[t]]
		var b: Vector3 = vertices[indices[t + 1]]
		var c: Vector3 = vertices[indices[t + 2]]
		if (b - a).cross(c - a).length_squared() > NO_AREA:
			faces.append(a)
			faces.append(b)
			faces.append(c)
	if not faces.is_empty():
		var shape := ConcavePolygonShape3D.new()
		shape.set_faces(faces)
		var collision := CollisionShape3D.new()
		collision.name = "Collision"
		collision.shape = shape
		body.add_child(collision)
	return faces


static func _own(node: Node, owner_: Node) -> void:
	for child: Node in node.get_children():
		child.owner = owner_
		_own(child, owner_)
