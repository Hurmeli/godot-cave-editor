class_name CaveCellBaker
extends RefCounted
## Bakes a CaveRock in cubes of rock, each a cell a CaveStreamer
## under the CaveRock loads near the players, instead of one scene for the whole cave
## (CaveBaker). A cave of hundreds of rooms cannot be baked or loaded in one go; baked in
## cubes, only the cubes whose shapes changed are baked again.
##
## Cubes are CUBE metres on a side, on multiples of CUBE in the cave's space (so a shape
## added far away moves no cube), cut to the grid the whole cave would be sampled on
## (CaveField.whole_grid). Each cube samples the grid points it owns plus PAD metres of
## its neighbours', from only the shapes that reach them; the grid and the noise are in
## the cave's space, so neighbours have exactly the same values where they overlap.
## Then, per cube:
##   mesh        the quads of the grid edges it owns (SurfaceNets.build_owned): the cubes'
##               meshes together are exactly the whole cave's, and meet without a seam.
##               Simplified like the whole cave's: Godot's simplifier keeps open borders
##               where they are, so simplified cubes still meet exactly
##   dark skin   the same, from every second grid point of the whole grid
##   loose       rock that hangs in the air taken out (CaveLoose), the same way as
##   pockets     small sealed air filled where it lies wholly in the cube's padded grid
##               (CaveField.fill_pockets_inside)
##   walls       the rays through thin rock from the air the cube owns
##               (CaveWallCheck.find_thin_candidates); the sky rule is applied at the end
##               with the sky's distance over the whole cave (CaveSky, from every cube's
##               air, kept in air/<cube>.bin for the next bake), so the answer is the
##               whole cave's check's
##   stones      the CaveStones' stones that land in the cube
##   frames      the frames in its passages whose foot is in the cube (CaveFrame)
## Navmeshes are baked per column of cubes (a column spans the whole cave's height, so
## a floor is never cut between two navmeshes), from the cubes' collision there and NAV_BORDER
## of the neighbours', trimmed back to the column so neighbours meet edge to edge, as the
## terrain chunks' do. The flat ground round the cave is a cell
## of its own, with its navmesh. A cave placed in the world with a ground it owns
## (CaveRock.ground and ground_rect) has no flat ground: its mesh is the ground out to the
## rect's edge, its side vertices put on the ground there (onto_ground), and its ground cell
## is only the block closing the rock underneath. Of a cave in somebody's terrain (CaveRock.terrain) only the
## ground round its openings is kept (CaveTerrain.drop_ground), with links to the terrain's navmesh.
##
## Written to world/generated/caves/<cave>_cells/ (ignored by git): cube_<x>_<y>_<z>.scn,
## column_<x>_<z>.scn, ground.scn, daylight.scn (CaveDaylight), bounce.scn (CaveBounce), earth.scn (CaveEarth), skylights.scn (CaveSkylights) and index.tres (CaveCellIndex), which keeps what each
## cell was made from (cube_key), so the next bake skips the cells that would come out the
## same. Crisp shapes are meshed by DualContouring.build_owned the same way. Not done yet:
## the sealed air report (CaveField.islands), which needs the whole cave. Rock that hangs in the air is taken
## out cube by cube, and what is too long for that is reported (CaveLoose).

## A cube's side, in metres.
const CUBE: float = 32.0
## Metres of the neighbours' grid each cube samples round its own: the wall check needs
## LEAK_PATH / 2 + min_wall (6 m) for its answer to be the same as with the whole cave,
## the column navmeshes NAV_BORDER, the dark skin and the mesh a cell or two.
const PAD: float = 7.0
## Navmesh baked this far past a column's sides, then trimmed (border_size).
const NAV_BORDER: float = 4.0
## Raised whenever the baker changes what it makes, so every cell is baked again.
const VERSION: int = 10
## The same for caves with built rooms and passages in them (CaveForm), and only for those.
const BUILT_VERSION: int = 5
## Load and unload radii of the cave's cells (as the Test 2 cave's): cubes holding the
## grass and the ground round the cave are surface cells, measured across; the rest
## inside cells, measured in 3D, and as far as CaveRock.sight if that is more.
const INSIDE_RADII := Vector2(60.0, 80.0)
const SURFACE_RADII := Vector2(300.0, 350.0)
## A cube reaching above this holds the grass: a surface cell.
const SURFACE_FROM: float = -3.0


static func inside_radii(rock: CaveRock) -> Vector2:
	return INSIDE_RADII + Vector2.ONE * maxf(rock.sight - INSIDE_RADII.x, 0.0)


## Where a cave's cells are baked to.
static func folder(rock: CaveRock) -> String:
	return rock.baked_path().get_basename() + "_cells"


static func index_path(rock: CaveRock) -> String:
	return folder(rock) + "/index.tres"


## Bakes the cave's cells, only those whose key changed unless all. Returns the stats,
## as CaveBaker.bake does for a whole cave, plus "cells" (baked and kept), "cube_seconds"
## (each baked cube's time) and "seconds" per stage summed over the cubes.
##
## out_dir: bake there instead of folder(rock) (the world's copy of a cave, WorldBaker).
## extra_nav: more walkable faces in the cave's space for the navmeshes (the terrain over
## the cave's block, where it lies in a hillside), so they reach onto it and meet the
## terrain's own navmeshes at the block's edge.
static func bake(rock: CaveRock, all: bool = false, out_dir: String = "",
		extra_nav: PackedVector3Array = PackedVector3Array()) -> Dictionary:
	var started: int = Time.get_ticks_usec()
	var frames: Array[Array] = CaveFrame.all(rock)
	var shapes: Array = rock.shapes()
	var crisp: bool = shapes.any(func(entry: Array) -> bool: return (entry[0] as Object).get("crisp") == true)
	var as_set: Array = CaveBaker.sharpen(rock, shapes)
	var noise: FastNoiseLite = CaveField.make_noise(rock.noise_seed, rock.noise_wavelength, rock.style)
	var amplitude: float = CaveField.noise_amplitude(rock.style)
	# With a ground the cave owns (CaveRock.ground_rect), its mesh is the ground out to the
	# rect's edge, where the terrain takes over: no flat slabs round it.
	var owns_ground: bool = rock.ground.is_valid() and rock.ground_rect.has_area()
	var lay: CaveTerrain = rock.lay
	var grid: Array = CaveField.whole_grid(shapes, rock.cell_size, rock.ground, rock.ground_rect)  # prepares the shapes
	var low: Vector3 = grid[0]
	var whole: Vector3i = grid[1]
	var cell: float = rock.cell_size
	var region := AABB(low, Vector3(whole - Vector3i.ONE) * cell)
	if owns_ground and not rock.ground_rect.grow(0.01).encloses(Rect2(region.position.x, region.position.z, region.size.x, region.size.z)):
		push_warning("CaveCellBaker: %s's shapes reach past its ground rect %s (region %s): its ground overlaps the terrain"
				% [rock.name, rock.ground_rect, region])
	var dir: String = out_dir if out_dir != "" else folder(rock)
	var index_file: String = dir + "/index.tres"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var old: CaveCellIndex = null
	if not all and ResourceLoader.exists(index_file):
		old = ResourceLoader.load(index_file, "", ResourceLoader.CACHE_MODE_IGNORE) as CaveCellIndex
	var index := CaveCellIndex.new()
	var material: ShaderMaterial = CaveBaker._material()
	var settings: Array = [VERSION, cell, rock.style, rock.noise_seed, rock.noise_wavelength, rock.mesh_error, rock.min_wall,
			owns_ground]
	if shapes.any(func(entry: Array) -> bool: return CaveForm.of(entry[0]) == CaveForm.Kind.BUILT):
		settings.append(BUILT_VERSION)
	CaveDressing.give_all(material, rock)
	if out_dir != "":  # nobody gives a cave's copy in the world its materials when it is loaded
		settings.append_array(CaveDressing.state(rock))
	if lay != null:
		lay.find_mouths(shapes, noise, amplitude)
	var states: Array = _shape_states(rock, shapes)
	var wardrobe: CaveDressing.Wardrobe = CaveDressing.of(shapes)

	var seconds: Dictionary = {"field": 0.0, "pockets": 0.0, "mesh": 0.0, "simplify": 0.0, "dark": 0.0, "walls": 0.0, "nav": 0.0}
	var totals: Dictionary = {"points": 0, "vertices": 0, "triangles": 0, "sampled_triangles": 0, "dark_triangles": 0, "dark_cut": 0, "dark_left_out": 0,
			"pockets_filled": 0, "nav_polygons": 0}
	var stones: Dictionary = {"asked": 0, "placed": 0}
	var cube_seconds: Dictionary = {}
	var loose: int = 0  # pieces taken out; one across two cubes counts twice
	var baked: PackedStringArray = []
	var kept: PackedStringArray = []
	var faces: Dictionary[Vector3i, PackedVector3Array] = {}  # each cube's collision, for the navmeshes
	var columns: Dictionary[Vector2i, Array] = {}  # column -> its cubes' names
	var first: Vector3i = Vector3i((region.position / CUBE).floor())
	var last: Vector3i = Vector3i((region.end / CUBE).ceil()) - Vector3i.ONE
	var pad: int = ceili(PAD / cell)
	var cubes: Array[Dictionary] = []
	var to_bake: int = 0
	for cz: int in range(first.z, last.z + 1):
		for cy: int in range(first.y, last.y + 1):
			for cx: int in range(first.x, last.x + 1):
				var c := Vector3i(cx, cy, cz)
				var own_lo: Vector3i = _point_of(Vector3(c) * CUBE, low, cell).clamp(Vector3i.ZERO, whole)
				var own_hi: Vector3i = _point_of(Vector3(c + Vector3i.ONE) * CUBE, low, cell).clamp(Vector3i.ZERO, whole)
				if own_hi.x <= own_lo.x or own_hi.y <= own_lo.y or own_hi.z <= own_lo.z:
					continue
				# The padded grid, its corner on an even point (the dark skin reads every
				# second point of the whole grid).
				var pad_lo: Vector3i = (own_lo - Vector3i.ONE * pad).max(Vector3i.ZERO)
				pad_lo = Vector3i(pad_lo.x - pad_lo.x % 2, pad_lo.y - pad_lo.y % 2, pad_lo.z - pad_lo.z % 2)
				var pad_hi: Vector3i = (own_hi + Vector3i.ONE * (pad + 1)).min(whole)
				var own_box := AABB(low + Vector3(own_lo) * cell, Vector3(own_hi - own_lo) * cell)
				var pad_box := AABB(low + Vector3(pad_lo) * cell, Vector3(pad_hi - pad_lo - Vector3i.ONE) * cell)
				var file: String = "cube_%d_%d_%d" % [cx, cy, cz]
				var path: String = "%s/%s.scn" % [dir, file]
				var key: int = cube_key(settings + [lay.key_of(pad_box)] if lay != null else settings, states, own_box, pad_box, region)
				var same: bool = old != null and old.keys.get(file, 0) == key \
						and (old.empty.has(file) or ResourceLoader.exists(path)) and FileAccess.file_exists(_air_path(dir, file))
				if not same:
					to_bake += 1
				cubes.append({"c": c, "own_lo": own_lo, "own_hi": own_hi, "pad_lo": pad_lo, "pad_hi": pad_hi,
						"own_box": own_box, "file": file, "path": path, "key": key, "same": same})
	# Baking many cubes, each cube's own grid points are sampled once and the padded grids
	# put together from them (a cube's padding is its neighbours' own points); baking a
	# few, each samples its padded grid itself.
	var cores := Cores.new(shapes, cell, noise, amplitude, low, whole)
	cores.ground = rock.ground
	var use_cores: bool = to_bake * 3 > cubes.size()
	var sky := CaveSky.new(low, cell, whole)
	var candidates: Array = []  # every cube's thin rays, the sky rule not yet applied
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir + "/air"))
	for cube: Dictionary in cubes:
		var c: Vector3i = cube["c"]
		var file: String = cube["file"]
		var path: String = cube["path"]
		index.keys[file] = cube["key"]
		var own_lo: Vector3i = cube["own_lo"]
		var own_hi: Vector3i = cube["own_hi"]
		if cube["same"] and old.empty.has(file):
			kept.append(file)  # no surface last time either: no cell
			index.empty.append(file)
			sky.add_cube(c, own_lo, own_hi, _load_air(dir, file, own_hi - own_lo))
			if old.empty_candidates.has(file):
				index.empty_candidates[file] = old.empty_candidates[file]
				candidates.append_array(old.empty_candidates[file])
			continue
		var scene: Node3D
		var kept_before: bool = cube["same"]
		if kept_before:
			kept.append(file)
			scene = (ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene).instantiate()
			sky.add_cube(c, own_lo, own_hi, _load_air(dir, file, own_hi - own_lo))
		else:
			var cube_started: int = Time.get_ticks_usec()
			var field: CaveField
			if use_cores:
				cores.forget_before(c.z - 1)
				field = cores.padded(cube["pad_lo"], cube["pad_hi"])
			else:
				field = CaveField.sample_part(shapes, cell, noise, amplitude, low, cube["pad_lo"],
						cube["pad_hi"] - cube["pad_lo"], false, rock.ground)
			loose += CaveLoose.drop(field)
			var mask: PackedByteArray = CaveSky.mask_of(field, own_lo, own_hi)
			_save_air(dir, file, mask)
			sky.add_cube(c, own_lo, own_hi, mask)
			seconds["field"] += (Time.get_ticks_usec() - cube_started) / 1e6
			var mesher: Callable = func(f: CaveField) -> Dictionary: return \
					DualContouring.build_owned(f, shapes, noise, amplitude, whole, own_lo, own_hi) if crisp \
					else SurfaceNets.build_owned(f, whole, own_lo, own_hi)
			var made: Array = _bake_cube(rock, field, mesher, crisp, whole, own_lo, own_hi, cube["own_box"], material, seconds,
					wardrobe, noise, amplitude)
			scene = made[0]
			if scene != null:
				CaveFrame.put(frames, scene, material, cube["own_box"])
			if scene == null and not (made[1] as Array).is_empty():
				index.empty_candidates[file] = made[1]
				candidates.append_array(made[1])
			cube_seconds[file] = (Time.get_ticks_usec() - cube_started) / 1e6
			baked.append(file)
		if scene == null:
			index.empty.append(file)
			continue
		var own_box: AABB = cube["own_box"]
		var cx: int = c.x
		var cz: int = c.z
		var stats: Dictionary = scene.get_meta(&"cube")
		for name_: String in totals:
			totals[name_] += stats.get(name_, 0)
		candidates.append_array(stats["thin_candidates"])
		stones["asked"] += stats["stones"]["asked"]
		stones["placed"] += stats["stones"]["placed"]
		faces[c] = _faces_of(scene)
		if not kept_before:
			_save(scene, path)
		var surface: bool = own_box.end.y > (SURFACE_FROM if lay == null else SURFACE_FROM + lay.lowest(own_box))
		var radii: Vector2 = SURFACE_RADII if surface else inside_radii(rock)
		index.add(path, own_box, surface, radii.x, radii.y)
		var column := Vector2i(cx, cz)
		if not columns.has(column):
			columns[column] = []
		columns[column].append(file)
		scene.free()

	# Navmeshes, a column of cubes at a time.
	var lap: int = Time.get_ticks_usec()
	var ground_faces: PackedVector3Array = PackedVector3Array() if owns_ground else _ground_faces(region, rock.ground_extent)
	ground_faces.append_array(extra_nav)
	var extra_key: int = hash(var_to_str(extra_nav)) if not extra_nav.is_empty() else 0
	# The navmeshes reach up to the highest walkable face (a hill over the cave).
	var nav_height: float = region.size.y
	for v: Vector3 in extra_nav:
		nav_height = maxf(nav_height, v.y - region.position.y)
	var ruin_faces := PackedVector3Array()
	for entry: Array in rock.ruins():
		ruin_faces.append_array((entry[0] as RuinPiece).collision_faces(entry[1]))
	var waters: Array[CaveLiquid] = _pour(rock, faces)
	CaveRiver.join(waters)
	var steam: CaveSteam = CaveSteam.rise_from(waters)
	# A climb belongs to the column at its lip. Its landing can be across a seam.
	var pending: Dictionary[Vector2i, NavigationRegion3D] = {}
	var triangles := CaveClimbLinks._Triangles.new()
	for column: Vector2i in columns:
		var file: String = "column_%d_%d" % [column.x, column.y]
		var path: String = "%s/%s.scn" % [dir, file]
		var near: Array = []
		for dx: int in [-1, 0, 1]:
			for dz: int in [-1, 0, 1]:
				for name_: String in columns.get(column + Vector2i(dx, dz), []):
					near.append([name_, index.keys[name_]])
		var key: int = hash(["climbs-v1", settings, near, region, var_to_str(ruin_faces.size()), extra_key])
		var box := AABB(Vector3(column.x * CUBE, region.position.y - 1.0, column.y * CUBE),
				Vector3(CUBE, nav_height + 2.0, CUBE))
		var inside: Rect2 = Rect2(box.position.x, box.position.z, CUBE, CUBE).intersection(
				Rect2(region.position.x, region.position.z, region.size.x, region.size.z))
		box.position.x = inside.position.x
		box.position.z = inside.position.y
		box.size.x = inside.size.x
		box.size.z = inside.size.y
		var wet: Array[CaveLiquid] = waters.filter(func(water: CaveLiquid) -> bool: return water.pool.box().intersects(inside.grow(NAV_BORDER)))
		if not wet.is_empty():
			key = hash([key, ShallowNavmesh.WADES, wet.map(func(water: CaveLiquid) -> Array: return [water.position.y, water.pool.box(), water.pool.area(), water.pool.roofed_area(), water.pool.highest()])])
			if wet.any(func(water: CaveLiquid) -> bool: return water is CaveLava):
				key = hash([key, CaveLava.CLEAR])
		index.keys[file] = key
		if old == null or old.keys.get(file, 0) != key or not ResourceLoader.exists(path):
			var source := NavigationMeshSourceGeometryData3D.new()
			for c: Vector3i in faces:
				if absi(c.x - column.x) <= 1 and absi(c.z - column.y) <= 1 and not faces[c].is_empty():
					source.add_faces(ShallowNavmesh.cut_beds(faces[c], wet), Transform3D.IDENTITY)  # empty: only the dark skin there
			if not ground_faces.is_empty():
				source.add_faces(ground_faces, Transform3D.IDENTITY)
			if not ruin_faces.is_empty():
				source.add_faces(ruin_faces, Transform3D.IDENTITY)
			var region_node: NavigationRegion3D = _nav_region(source, box)
			index.nav_polygons[file] = region_node.navigation_mesh.get_polygon_count()
			pending[column] = region_node
			triangles.add(region_node.navigation_mesh)
			baked.append(file)
		else:
			kept.append(file)
			index.nav_polygons[file] = old.nav_polygons.get(file, 0)
		totals["nav_polygons"] += index.nav_polygons[file]
		index.add(path, box, false, inside_radii(rock).x, inside_radii(rock).y)

	# Include the neighbours kept from an earlier bake in the landing search too.
	var loaded: Dictionary[Vector2i, bool] = {}
	for column: Vector2i in pending:
		for dx: int in [-1, 0, 1]:
			for dz: int in [-1, 0, 1]:
				var other := column + Vector2i(dx, dz)
				if not columns.has(other) or pending.has(other) or loaded.has(other):
					continue
				var path: String = "%s/column_%d_%d.scn" % [dir, other.x, other.y]
				var kept_root := (ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene).instantiate()
				triangles.add((kept_root.get_node("Navigation") as NavigationRegion3D).navigation_mesh)
				kept_root.free()
				loaded[other] = true
	for column: Vector2i in pending:
		var region_node: NavigationRegion3D = pending[column]
		if region_node.navigation_mesh.get_polygon_count() > 0:
			# One padded, full-height column at a time, including drops through cube floors.
			var start := Vector3(column.x * CUBE - PAD, low.y, column.y * CUBE - PAD)
			var end := start + Vector3(CUBE + 2.0 * PAD, region.size.y, CUBE + 2.0 * PAD)
			var lo: Vector3i = _point_of(start, low, cell).max(Vector3i.ZERO)
			var hi: Vector3i = (_point_of(end, low, cell) + Vector3i.ONE).min(whole)
			cores.forget_before(column.y - 1)
			var field: CaveField = cores.padded(lo, hi)
			var climbs := CaveClimbLinks.find(region_node.navigation_mesh, field, triangles)
			CaveClimbLinks.add_links(region_node, climbs)
		var root := Node3D.new()
		root.name = "Column"
		region_node.name = "Navigation"
		root.add_child(region_node)
		_save(root, "%s/column_%d_%d.scn" % [dir, column.x, column.y])
		root.free()

	# The flat ground round the cave, with its navmesh (with a ground it owns, only the
	# block closing the rock underneath).
	var ground_path: String = "%s/ground.scn" % dir
	# Its navmeshes reach NAV_BORDER over the cubes along the cave's sides.
	var inner: Rect2 = Rect2(region.position.x, region.position.z, region.size.x, region.size.z).grow(-NAV_BORDER)
	var edge_keys: Array = []
	for cube: Dictionary in cubes:
		var own: AABB = cube["own_box"]
		if not inner.encloses(Rect2(own.position.x, own.position.z, own.size.x, own.size.z)):
			edge_keys.append(cube["key"])
	var ground_key: int = hash([settings, region, rock.ground_extent, edge_keys, extra_key])
	if lay != null:
		ground_key = hash([ground_key, var_to_str(lay.links())])
	index.keys["ground"] = ground_key
	if old == null or old.keys.get("ground", 0) != ground_key or not ResourceLoader.exists(ground_path):
		var ground: Node3D = _under(region, material) if owns_ground else _ground(rock, region, material, faces, ground_faces, nav_height)
		if lay != null:
			_link(ground, lay)
		_save(ground, ground_path)
		ground.free()
		baked.append("ground")
	else:
		kept.append("ground")
	var ground_box := AABB(Vector3(region.position.x - rock.ground_extent, region.position.y - CaveBaker.SLAB_BELOW,
			region.position.z - rock.ground_extent), Vector3(region.size.x + 2.0 * rock.ground_extent,
			-(region.position.y - CaveBaker.SLAB_BELOW), region.size.z + 2.0 * rock.ground_extent))
	if owns_ground:
		ground_box = AABB(region.position - Vector3(0, CaveBaker.SLAB_BELOW, 0), Vector3(region.size.x, CaveBaker.SLAB_BELOW, region.size.z))
	index.add(ground_path, ground_box, true, SURFACE_RADII.x, SURFACE_RADII.y)
	seconds["nav"] += (Time.get_ticks_usec() - lap) / 1e6
	CaveBaker.unsharpen(as_set)

	# The wall check's sky rule, with the sky's distance over the whole cave.
	# No cube baked again: the air and the starts are as they were, so the answer is too.
	lap = Time.get_ticks_usec()
	var thin: Array[Dictionary] = []
	var floating: Array = []  # what hangs in the air and was too long to take out: a block that misses its walls
	var unchanged: bool = old != null and old.stats.has("thin_walls") and old.stats.get("starts") == rock.starts() \
			and not Array(baked).any(func(f: String) -> bool: return f.begins_with("cube_"))
	if unchanged:
		thin.assign(old.stats["thin_walls"])
		floating = old.stats.get("floating_rock", [])
	var daylight_path: String = "%s/daylight.scn" % dir
	index.add(daylight_path, region, false, CaveDaylight.RADII.x, CaveDaylight.RADII.y)
	if not unchanged:
		sky.spread(rock.starts())
		seconds["sky"] = (Time.get_ticks_usec() - lap) / 1e6
		thin = CaveWallCheck.thin_from_candidates(candidates, sky)
		for piece: Dictionary in CaveLoose.pieces(sky):
			piece.erase("rows")
			floating.append(piece)
	seconds["walls"] += (Time.get_ticks_usec() - lap) / 1e6
	if not unchanged or not ResourceLoader.exists(daylight_path):
		var daylight: CaveDaylight = CaveDaylight.from_sky(sky)
		_save(daylight, daylight_path)
		daylight.free()
	var earth_path: String = "%s/earth.scn" % dir
	index.add(earth_path, region, false, CaveDaylight.RADII.x, CaveDaylight.RADII.y)
	if not unchanged or not ResourceLoader.exists(earth_path):
		lap = Time.get_ticks_usec()
		var earth: CaveEarth = CaveEarth.of(sky)
		_save(earth, earth_path, ResourceSaver.FLAG_COMPRESS)  # mostly none
		earth.free()
		seconds["earth"] = (Time.get_ticks_usec() - lap) / 1e6
	var skylights: CaveSkylights = CaveSkylights.find(sky, rock.ground)
	if skylights != null:
		index.add("%s/skylights.scn" % dir, region, false, CaveDaylight.RADII.x, CaveDaylight.RADII.y)
		_save(skylights, "%s/skylights.scn" % dir)
		skylights.free()
	var lamps: Array[Dictionary] = _save_crystals(rock, dir, faces, index)
	lamps.append_array(CaveLava.lamps_of(waters))
	lap = Time.get_ticks_usec()
	var bounce: CaveBounce = CaveBounceBaker.of(sky, lamps, func(at: Vector3) -> bool: return CaveLava.hides(waters, at))
	if bounce != null:
		index.add("%s/bounce.scn" % dir, region, false, CaveDaylight.RADII.x, CaveDaylight.RADII.y)
		_save(bounce, "%s/bounce.scn" % dir, ResourceSaver.FLAG_COMPRESS)  # mostly none
		bounce.free()
	seconds["bounce"] = (Time.get_ticks_usec() - lap) / 1e6
	_save_water(rock, dir, waters, index)
	if steam != null:
		var over_it := AABB(steam.places[0], Vector3.ZERO)
		for place: Vector3 in steam.places:
			over_it = over_it.expand(place)
		index.add("%s/steam.scn" % dir, over_it.grow(CaveSteam.HIGH.y), false, inside_radii(rock).x, inside_radii(rock).y)
		_save(steam, "%s/steam.scn" % dir)
		steam.free()
	_clear_old(dir, index)
	stones["asked"] = 0
	for node: Node in rock.find_children("*", "CaveStones", true, false):
		stones["asked"] += (node as CaveStones).stones.size()
	seconds["total"] = (Time.get_ticks_usec() - started) / 1e6
	var result: Dictionary = totals.duplicate()
	result.merge({
		"path": index_file, "thin_walls": thin, "min_wall": rock.min_wall, "region": region,
		"sealed_air": [], "floating_rock": floating, "stones": stones, "seconds": seconds,
		"cells": {"baked": baked, "kept": kept}, "cube_seconds": cube_seconds, "cube": CUBE, "starts": rock.starts(), "loose_dropped": loose,
	})
	if lay != null:
		result["terrain"] = lay.said()
		result["place"] = rock.global_transform
	index.stats = result
	var err: Error = ResourceSaver.save(index, index_file)
	if err != OK:
		push_error("CaveCellBaker: could not save %s (%s)" % [index_file, error_string(err)])
	print(summary(rock.name, result))
	return result


## One line for the log (CaveBaker.summary's), plus the cells baked and kept and the
## slowest cube.
static func summary(cave_name: String, stats: Dictionary) -> String:
	var cells: Dictionary = stats["cells"]
	var cube_seconds: Dictionary = stats["cube_seconds"]
	var slowest: String = ""
	var times: Array = cube_seconds.values()
	if not times.is_empty():
		times.sort()
		var mean: float = 0.0
		for t: float in times:
			mean += t
		mean /= times.size()
		slowest = ", cubes %.1f s on average, %.1f s at most" % [mean, times[times.size() - 1]]
	for what: String in ["sky", "bounce", "earth"]:
		slowest += ", %s %.1f s" % [what, (stats["seconds"] as Dictionary).get(what, 0.0)]
	return CaveBaker.summary(cave_name, stats).replace("[cave bake] %s:" % cave_name,
			"[cave bake] %s (cells: %d baked, %d kept%s):" % [cave_name, (cells["baked"] as Array).size(),
			(cells["kept"] as Array).size(), slowest])


## What a cube's bake is made from: the baker's version and the rock's settings, the
## cube's place, and the state of every shape that reaches its padded grid (with the
## whole cave's region where the cube meets its side, as the mesh's edge is pushed there).
static func cube_key(settings: Array, states: Array, own_box: AABB, pad_box: AABB, region: AABB) -> int:
	var parts: Array = [settings, own_box, pad_box]
	var edge: bool = not region.grow(-0.01).encloses(own_box)
	if edge:
		parts.append(region)
	for state: Array in states:
		if (state[0] as AABB).intersects(pad_box):
			parts.append(state[1])
	return hash(parts)


## Each shape (and built pillars, stones, ruins) with the box it reaches: [[box, hash of its state]].
static func _shape_states(rock: CaveRock, shapes: Array) -> Array:
	var states: Array = []
	for entry: Array in shapes:
		var shape: Object = entry[0]
		var margin: float = CaveForm.margin_of(shape) + rock.cell_size
		states.append([(shape.bounds(entry[1]) as AABB).grow(margin), _state(shape, entry[1])])
	for node: Node in rock.find_children("*", "", true, false):
		if node is CavePillar and (node as CavePillar).is_built() and (node as CavePillar).stands():
			var at: Transform3D = rock._to_cave(node)
			states.append([(node as CavePillar).bounds(at).grow(rock.cell_size), _state(node, at)])
		if node is CaveStones or (node is RuinPiece and not (node as RuinPiece).carve):
			# Stones drop onto floors and ruins stand on them: anywhere in the cave.
			states.append([AABB(Vector3(-1e6, -1e6, -1e6), Vector3(2e6, 2e6, 2e6)), _state(node, rock._to_cave(node))])
	return states


## A hash of an object's stored settings and its place.
static func _state(object: Object, place: Transform3D) -> int:
	var values: Array = [object.get_class(), place]
	if object.has_method(&"bake_state"):  # a passage's bridge (no node), a pillar, a room's channels
		var more: Array = object.call(&"bake_state")
		if not more.is_empty():
			values.append(more)
	for property: Dictionary in object.get_property_list():
		if property["usage"] & PROPERTY_USAGE_STORAGE and property["name"] != "script":
			var value: Variant = object.get(property["name"])
			values.append(var_to_str(value) if value is Object else value)
	return hash(var_to_str(values))


## The whole grid's point at or after a cave-space position (per axis).
static func _point_of(at: Vector3, low: Vector3, cell: float) -> Vector3i:
	return Vector3i(((at - low) / cell).round())


## One cube, from its padded grid (sampled, pockets not yet filled): [its node (Rock, Dark,
## Stones, its numbers in metadata "cube"), or null when it has no surface (all rock or
## all air); its wall check's rays (CaveWallCheck.find_thin_candidates)].
static func _bake_cube(rock: CaveRock, field: CaveField, mesher: Callable, crisp: bool, whole: Vector3i, own_lo: Vector3i,
		own_hi: Vector3i, own_box: AABB, material: ShaderMaterial, seconds: Dictionary, wardrobe: CaveDressing.Wardrobe,
		noise: FastNoiseLite, amplitude: float) -> Array:
	var lap: int = Time.get_ticks_usec()
	var pad_lo: Vector3i = field.offset
	var pockets: int = field.fill_pockets_inside(CaveBaker.POCKET_VOLUME)
	lap = _lap(seconds, "pockets", lap)
	var thin: Array = CaveWallCheck.find_thin_candidates(field, rock.min_wall, own_lo - pad_lo, own_hi - pad_lo)
	lap = _lap(seconds, "walls", lap)
	var surface: Dictionary = mesher.call(field)
	if rock.ground.is_valid() and rock.ground_rect.has_area():
		var region_end: Vector3 = field.grid_origin + Vector3(whole - Vector3i.ONE) * field.cell
		onto_ground(surface["vertices"], AABB(field.grid_origin, region_end - field.grid_origin), rock.ground, field.cell)
	if rock.lay != null:
		rock.lay.drop_ground(surface)
	lap = _lap(seconds, "mesh", lap)
	var sampled: int = (surface["indices"] as PackedInt32Array).size() / 3
	var dark: Dictionary = _dark(field, whole, own_lo, own_hi)
	lap = _lap(seconds, "dark", lap)
	if sampled == 0 and (dark["indices"] as PackedInt32Array).is_empty():
		return [null, thin]
	surface = CaveBaker.simplify(surface, rock.mesh_error)
	if rock.style == CaveRock.Style.GRANITE:
		surface = CaveBaker._flat(surface)
	elif crisp:
		surface = DualContouring.crease(surface, CaveBaker.CREASE)
	lap = _lap(seconds, "simplify", lap)

	var root := Node3D.new()
	root.name = "Cube"
	var vertices: PackedVector3Array = surface["vertices"]
	var indices: PackedInt32Array = surface["indices"]
	if not indices.is_empty():
		var body := StaticBody3D.new()  # layer world (1), detects nothing
		body.name = "Rock"
		body.collision_mask = 0
		var mesh_instance := MeshInstance3D.new()
		mesh_instance.name = "Mesh"
		mesh_instance.mesh = CaveBaker._mesh(vertices, surface["normals"], indices, material, rock.ground, CaveBaker.crusts_of(rock.shapes()),
				wardrobe, noise, amplitude)
		# Shadows from both sides: a roof's faces look down, away from the sun, and deep down
		# the grass over the cave is not loaded to shade it.
		mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
		body.add_child(mesh_instance)
		CaveBaker.add_collision(body, vertices, indices)
		root.add_child(body)
	if not (dark["indices"] as PackedInt32Array).is_empty():
		var black := StandardMaterial3D.new()
		black.albedo_color = Color.BLACK
		black.cull_mode = BaseMaterial3D.CULL_DISABLED
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = dark["vertices"]
		arrays[Mesh.ARRAY_NORMAL] = dark["normals"]
		arrays[Mesh.ARRAY_INDEX] = dark["indices"]
		var dark_mesh := ArrayMesh.new()
		dark_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		dark_mesh.surface_set_material(0, black)
		var dark_instance := MeshInstance3D.new()
		dark_instance.name = "Dark"
		dark_instance.mesh = dark_mesh
		dark_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(dark_instance)
	_stones(rock, field, own_box, material, root)
	root.set_meta(&"cube", {
		"points": field.values.size(), "vertices": vertices.size(), "triangles": indices.size() / 3,
		"sampled_triangles": sampled, "dark_triangles": (dark["indices"] as PackedInt32Array).size() / 3,
		"dark_cut": (dark["tucked"] as Vector2i).x, "dark_left_out": (dark["tucked"] as Vector2i).y,
		"pockets_filled": pockets, "thin_candidates": thin, "stones": root.get_meta(&"stones"),
	})
	return [root, thin]


## Puts the mesh's vertices on the region's x and z sides within a cell of the ground
## (square to it: more up and down on a slope) onto it, so the mesh's edge is the edge of the ground the terrain beyond draws. Along the
## side each goes to the start of its cell (a grid point), so the edge has a vertex at
## every grid point and follows a ground drawn flat between grid points (the terrain's 2 m
## grid is on the cave's grid) exactly, with no pinholes where the ground bends; then onto
## the ground's height (SurfaceNets puts most there already; a cell the ground crosses only
## inside, not on the side, leaves its vertex up to a cell off). The same vertex comes out
## the same in every cube.
static func onto_ground(vertices: PackedVector3Array, region: AABB, ground: Callable, cell: float) -> void:
	for n: int in vertices.size():
		var v: Vector3 = vertices[n]
		var on_x: bool = absf(v.x - region.position.x) < 1e-4 or absf(v.x - region.end.x) < 1e-4
		var on_z: bool = absf(v.z - region.position.z) < 1e-4 or absf(v.z - region.end.z) < 1e-4
		if not on_x and not on_z:
			continue
		# Within a cell of the ground square to it: on a slope of gradient g the mesher's
		# vertex can be up to cell * (1 + g) above or below it.
		var h: float = ground.call(v.x, v.z)
		var g: float = maxf(absf((ground.call(v.x + cell, v.z) as float) - h), absf((ground.call(v.x, v.z + cell) as float) - h)) / cell
		g = maxf(g, maxf(absf((ground.call(v.x - cell, v.z) as float) - h), absf((ground.call(v.x, v.z - cell) as float) - h)) / cell)
		if absf(v.y - h) >= cell * (1.0 + g):
			continue
		if on_x and not on_z and absf(v.z - region.end.z) > 1e-4:
			v.z = region.position.z + floorf((v.z - region.position.z) / cell + 1e-4) * cell
		elif on_z and not on_x and absf(v.x - region.end.x) > 1e-4:
			v.x = region.position.x + floorf((v.x - region.position.x) / cell + 1e-4) * cell
		v.y = ground.call(v.x, v.z)
		vertices[n] = v


## A cube's collision faces (its rock's, its stones' and its frames'), for the navmeshes.
static func _faces_of(cube: Node3D) -> PackedVector3Array:
	var faces := PackedVector3Array()
	for path: String in ["Rock/Collision", "Stones/Collision", "Frames/Collision"]:
		var collision := cube.get_node_or_null(path) as CollisionShape3D
		if collision != null:
			faces.append_array((collision.shape as ConcavePolygonShape3D).get_faces())
	return faces


## Removes the cells of earlier bakes that this one no longer has. The game goes by the index,
## but the cave model and other tools read the folder.
static func _clear_old(dir: String, index: CellIndex) -> void:
	for file: String in DirAccess.get_files_at(dir):
		var ours: bool = file.ends_with(".scn") and (file.begins_with("cube_") or file.begins_with("column_") or file.begins_with("crystal_") or file.begins_with("water_")
				or file == "skylights.scn" or file == "bounce.scn")
		if ours and not index.paths.has(dir + "/" + file):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(dir + "/" + file))


## The cave's crystals on its rock, a cell for each (quick, so always all of them), loaded from
## as far as the cubes are: crystal_<n>.scn. Returns their lamps (CaveBounceBaker).
static func _save_crystals(rock: CaveRock, dir: String, faces: Dictionary[Vector3i, PackedVector3Array], index: CaveCellIndex) -> Array[Dictionary]:
	var count: int = 0
	var lamps: Array[Dictionary] = []
	var rocks: Dictionary[Vector3i, TriangleMesh] = {}  # of the cubes round them, for their halos' shadows
	var others: Array[Array] = []
	for node: Node in rock.find_children("*", "CaveCrystal", true, false):
		var crystal := node as CaveCrystal
		var place: Transform3D = rock._to_cave(crystal)
		# Only the cubes its way to the rock goes through, the nearest first.
		var way: Vector3 = -place.basis.y.normalized()
		var on_way: Array[Vector3i] = []
		for far: int in range(0, int(CaveCrystal.REACH) + 1, 2):
			var c := Vector3i(((place.origin + way * far) / CUBE).floor())
			if not on_way.has(c) and faces.has(c):
				on_way.append(c)
		var landed: Array = []
		for c: Vector3i in on_way:
			landed = CaveCrystal.land(place, faces[c])
			if not landed.is_empty():
				break
		if landed.is_empty():
			push_warning("[cave bake] %s: no rock within %.0f m of %s for %s" % [rock.name, CaveCrystal.REACH, place.origin, crystal.name])
			continue
		var stands: Transform3D = CaveCrystal.stood(landed[0], landed[1])
		# As far as its glow and the way past it go.
		var round_it := AABB(landed[0], Vector3.ZERO).grow(maxf(CaveCrystalFit.ROUND + crystal.size, crystal.size * 2.0 + 1.0))
		var beside: Array[TriangleMesh] = []
		var fit := CaveCrystalFit.new()
		for c: Vector3i in faces:
			var cube := AABB(Vector3(c) * CUBE, Vector3.ONE * CUBE)
			if cube.intersects(round_it) and not faces[c].is_empty():
				if not rocks.has(c):
					rocks[c] = TriangleMesh.new()
					rocks[c].create_from_faces(faces[c])
				beside.append(rocks[c])
				fit.add(faces[c], rocks[c], cube)
		var crystals: Array[Dictionary] = fit.left(CaveCrystal.crystals(crystal.size, crystal.look_seed, crystal.form), stands)
		CaveCrystalFit.say(rock, crystal, fit.warnings(rock, crystal, crystals, stands, others))
		others.append([landed[0], crystal.size])
		var grown: Node3D = crystal.grown(landed[0], landed[1], crystals)
		CaveCrystal.shade(grown, beside)
		var path: String = "%s/crystal_%d.scn" % [dir, count]
		_save(grown, path)
		lamps.append_array(CaveCrystal.lamps_of(grown))
		grown.free()
		index.add(path, AABB(landed[0], Vector3.ZERO).grow(crystal.size), false, inside_radii(rock).x, inside_radii(rock).y)
		count += 1
	return lamps


## The cave's water poured into its rock.
static func _pour(rock: CaveRock, faces: Dictionary[Vector3i, PackedVector3Array]) -> Array[CaveLiquid]:
	var waters: Array[CaveLiquid] = []
	for node: Node in rock.find_children("*", "CaveWater", true, false):
		var source := node as CaveWater
		var place: Transform3D = rock._to_cave(source)
		var box: AABB = source.box_at(place)
		var round_it := PackedVector3Array()
		for c: Vector3i in faces:
			if box.intersects(AABB(Vector3(c) * CUBE, Vector3.ONE * CUBE)):
				round_it.append_array(faces[c])
		var water: CaveLiquid = source.filled(place, round_it)
		if water != null:
			waters.append(water)
	return waters


## A cell for each (always all of them): water_<n>.scn.
static func _save_water(rock: CaveRock, dir: String, waters: Array[CaveLiquid], index: CaveCellIndex) -> void:
	for n: int in waters.size():
		var path: String = "%s/water_%d.scn" % [dir, n]
		var over: Rect2 = waters[n].pool.box()
		index.add(path, AABB(Vector3(over.position.x, waters[n].position.y - 1.0, over.position.y), Vector3(over.size.x, 2.0 + waters[n].pool.highest(), over.size.y)),
				false, inside_radii(rock).x, inside_radii(rock).y)
		_save(waters[n], path)
		waters[n].free()


## The dark skin's mesh for the cube: DARK_DEPTH inside the rock, from every second
## point of the whole grid (as CaveBaker._deeper reads the whole field).
static func _dark(field: CaveField, whole: Vector3i, own_lo: Vector3i, own_hi: Vector3i) -> Dictionary:
	var stride: int = CaveBaker.DARK_STRIDE
	var deeper := CaveField.new()
	deeper.cell = field.cell * stride
	deeper.grid_origin = field.grid_origin
	deeper.offset = field.offset / stride  # field.offset is even
	deeper.origin = deeper.grid_origin + Vector3(deeper.offset) * deeper.cell
	deeper.size = (field.size - Vector3i.ONE) / stride + Vector3i.ONE
	deeper.values.resize(deeper.size.x * deeper.size.y * deeper.size.z)
	for k: int in deeper.size.z:
		for j: int in deeper.size.y:
			for i: int in deeper.size.x:
				deeper.values[deeper.index(i, j, k)] = field.values[field.index(i * stride, j * stride, k * stride)] - CaveBaker.DARK_DEPTH
	var whole_coarse: Vector3i = (whole - Vector3i.ONE) / stride + Vector3i.ONE
	var lo := Vector3i(ceili(own_lo.x / float(stride)), ceili(own_lo.y / float(stride)), ceili(own_lo.z / float(stride)))
	var hi := Vector3i(ceili(own_hi.x / float(stride)), ceili(own_hi.y / float(stride)), ceili(own_hi.z / float(stride))).min(whole_coarse)
	var dark: Dictionary = CaveBaker._simplify(SurfaceNets.build_owned(deeper, whole_coarse, lo, hi), CaveBaker.DARK_ERROR)
	dark["tucked"] = CaveBaker.tuck_in(dark, field)
	return dark


## The stones that land in the cube (CaveBaker._stones' for one cube), under root.
static func _stones(rock: CaveRock, field: CaveField, own_box: AABB, material: Material, root: Node3D) -> void:
	var placed: Array[Dictionary] = []
	var asked: int = 0
	for node: Node in rock.find_children("*", "CaveStones", true, false):
		var stones := node as CaveStones
		for stone: Dictionary in stones.placed(rock._to_cave(stones), field):
			if own_box.has_point((stone["transform"] as Transform3D).origin):
				placed.append(stone)
	# Stones asked for are counted where they would land; those that do not land anywhere
	# are not counted in any cube (the whole bake counts them as asked).
	asked = placed.size()
	root.set_meta(&"stones", {"asked": asked, "placed": placed.size()})
	var faces := PackedVector3Array()
	if placed.is_empty():
		return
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


## The flat ground near the cave the navmeshes reach onto (as the whole bake's).
static func _ground_faces(region: AABB, extent: float) -> PackedVector3Array:
	var faces := PackedVector3Array()
	for slab: Rect2 in CaveBaker._slabs(region, extent):
		var near: Rect2 = slab.intersection(Rect2(region.position.x, region.position.z,
				region.size.x, region.size.z).grow(CaveBaker.NAV_GROUND))
		if near.has_area():
			var a := Vector3(near.position.x, 0, near.position.y)
			var b := Vector3(near.end.x, 0, near.position.y)
			var c := Vector3(near.end.x, 0, near.end.y)
			var d := Vector3(near.position.x, 0, near.end.y)
			faces.append_array([a, b, c, a, c, d])
	return faces


## The ground cell of a cave whose mesh is the ground over its block: the block under the
## baked area with its dark box, closing the rock underneath (its sides are under the terrain).
static func _under(region: AABB, material: ShaderMaterial) -> Node3D:
	var root := Node3D.new()
	root.name = "Ground"
	var ground := StaticBody3D.new()  # layer world (1), detects nothing
	ground.name = "Ground"
	ground.collision_mask = 0
	var bottom: float = region.position.y
	CaveBaker._add_box(ground, Rect2(region.position.x, region.position.z, region.size.x, region.size.z),
			bottom - CaveBaker.SLAB_BELOW, bottom, material)
	root.add_child(ground)
	var black := StandardMaterial3D.new()
	black.albedo_color = Color.BLACK
	black.cull_mode = BaseMaterial3D.CULL_DISABLED
	var inside := AABB(Vector3(region.position.x, bottom - CaveBaker.SLAB_BELOW, region.position.z),
			Vector3(region.size.x, CaveBaker.SLAB_BELOW, region.size.z)).grow(-CaveBaker.DARK_DEPTH)
	var box := BoxMesh.new()
	box.size = inside.size
	box.material = black
	var dark_box := MeshInstance3D.new()
	dark_box.name = "Dark"
	dark_box.mesh = box
	dark_box.position = inside.get_center()
	dark_box.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(dark_box)
	return root


## The ways between a terrain's navmesh and the cave's (CaveTerrain.links).
static func _link(root: Node3D, lay: CaveTerrain) -> void:
	for ends: PackedVector3Array in lay.links():
		var link := NavigationLink3D.new()
		link.name = "FromTerrain%d" % root.get_child_count()
		link.start_position = ends[0]
		link.end_position = ends[1]
		root.add_child(link)


## The ground cell: the slabs round the cave and the block under it with their dark
## boxes (as CaveBaker's), and navmeshes over the ground near the cave, one per slab.
static func _ground(rock: CaveRock, region: AABB, material: ShaderMaterial, faces: Dictionary[Vector3i, PackedVector3Array],
		ground_faces: PackedVector3Array, nav_height: float) -> Node3D:
	var root := Node3D.new()
	root.name = "Ground"
	var ground := StaticBody3D.new()  # layer world (1), detects nothing
	ground.name = "Ground"
	ground.collision_mask = 0
	var bottom: float = region.position.y
	for slab: Rect2 in CaveBaker._slabs(region, rock.ground_extent):
		CaveBaker._add_box(ground, slab, bottom - CaveBaker.SLAB_BELOW, 0.0, material)
	CaveBaker._add_box(ground, Rect2(region.position.x, region.position.z, region.size.x, region.size.z),
			bottom - CaveBaker.SLAB_BELOW, bottom, material)
	root.add_child(ground)
	var black := StandardMaterial3D.new()
	black.albedo_color = Color.BLACK
	black.cull_mode = BaseMaterial3D.CULL_DISABLED
	var hollows: Array[AABB] = [AABB(Vector3(region.position.x, bottom - CaveBaker.SLAB_BELOW, region.position.z),
			Vector3(region.size.x, CaveBaker.SLAB_BELOW, region.size.z))]
	for slab: Rect2 in CaveBaker._slabs(region, rock.ground_extent):
		hollows.append(AABB(Vector3(slab.position.x, bottom - CaveBaker.SLAB_BELOW, slab.position.y),
				Vector3(slab.size.x, CaveBaker.SLAB_BELOW - bottom, slab.size.y)))
	var dark := Node3D.new()
	dark.name = "Dark"
	for hollow: AABB in hollows:
		var inside: AABB = hollow.grow(-CaveBaker.DARK_DEPTH)
		if not inside.has_volume():
			continue
		var box := BoxMesh.new()
		box.size = inside.size
		box.material = black
		var dark_box := MeshInstance3D.new()
		dark_box.mesh = box
		dark_box.position = inside.get_center()
		dark_box.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		dark.add_child(dark_box)
	root.add_child(dark)
	# Navmeshes over the ground near the cave, one per slab, with the rock along the
	# cave's side in the source so they meet the columns' navmeshes there.
	var region_rect := Rect2(region.position.x, region.position.z, region.size.x, region.size.z)
	var n: int = 0
	for slab: Rect2 in CaveBaker._slabs(region, rock.ground_extent):
		var near: Rect2 = slab.intersection(region_rect.grow(CaveBaker.NAV_GROUND))
		if not near.has_area():
			continue
		var source := NavigationMeshSourceGeometryData3D.new()
		source.add_faces(ground_faces, Transform3D.IDENTITY)
		var reach: Rect2 = near.grow(NAV_BORDER)
		for c: Vector3i in faces:
			var cube_rect := Rect2(c.x * CUBE, c.z * CUBE, CUBE, CUBE)
			if cube_rect.intersects(reach) and not faces[c].is_empty():
				source.add_faces(faces[c], Transform3D.IDENTITY)
		var box := AABB(Vector3(near.position.x, region.position.y - 1.0, near.position.y),
				Vector3(near.size.x, nav_height + 2.0, near.size.y))
		var navigation: NavigationRegion3D = _nav_region(source, box)
		navigation.name = "Navigation%d" % n
		n += 1
		root.add_child(navigation)
	return root


## A navigation region baked from source over box, NAV_BORDER past its sides and
## trimmed back, so neighbouring ones meet edge to edge.
static func _nav_region(source: NavigationMeshSourceGeometryData3D, box: AABB) -> NavigationRegion3D:
	var navmesh := NavigationMesh.new()
	navmesh.agent_radius = CaveSettings.of(CaveSettings.WALKER_RADIUS)
	navmesh.agent_height = CaveSettings.of(CaveSettings.WALKER_HEIGHT)
	navmesh.agent_max_climb = CaveBaker.NAV_MAX_CLIMB
	navmesh.detail_sample_distance = 2.0
	navmesh.detail_sample_max_error = 0.25
	var bounds: AABB = box
	bounds.position -= Vector3(NAV_BORDER, 0.0, NAV_BORDER)
	bounds.size += Vector3(2.0 * NAV_BORDER, 0.0, 2.0 * NAV_BORDER)
	navmesh.filter_baking_aabb = bounds
	navmesh.border_size = NAV_BORDER
	NavigationServer3D.bake_from_source_geometry_data(navmesh, source)
	var region := NavigationRegion3D.new()
	region.navigation_mesh = navmesh
	return region


static func _save(root: Node, path: String, flags: ResourceSaver.SaverFlags = ResourceSaver.FLAG_NONE) -> void:
	CaveBaker._own(root, root)
	var packed := PackedScene.new()
	packed.pack(root)
	var err: Error = ResourceSaver.save(packed, path, flags)
	if err != OK:
		push_error("CaveCellBaker: could not save %s (%s)" % [path, error_string(err)])


static func _air_path(dir: String, file: String) -> String:
	return "%s/air/%s.bin" % [dir, file]


## A cube's air (CaveSky), compressed: mostly all rock or all air, so it packs small.
static func _save_air(dir: String, file: String, mask: PackedByteArray) -> void:
	var out := FileAccess.open(_air_path(dir, file), FileAccess.WRITE)
	if out == null:
		push_error("CaveCellBaker: could not write %s" % _air_path(dir, file))
		return
	out.store_buffer(mask.compress(FileAccess.COMPRESSION_ZSTD))


static func _load_air(dir: String, file: String, size: Vector3i) -> PackedByteArray:
	var packed: PackedByteArray = FileAccess.get_file_as_bytes(_air_path(dir, file))
	return packed.decompress(size.x * size.y * size.z, FileAccess.COMPRESSION_ZSTD)


static func _lap(seconds: Dictionary, label: String, since: int) -> int:
	var now: int = Time.get_ticks_usec()
	seconds[label] += (now - since) / 1e6
	return now


## The cubes' own grid points, sampled once each, and padded grids put together from them.
class Cores:
	var shapes: Array
	var cell: float
	var noise: FastNoiseLite
	var amplitude: float
	var low: Vector3
	var whole: Vector3i
	var ground: Callable = Callable()
	var _cores: Dictionary[Vector3i, CaveField] = {}

	func _init(shapes_: Array, cell_: float, noise_: FastNoiseLite, amplitude_: float, low_: Vector3, whole_: Vector3i) -> void:
		shapes = shapes_
		cell = cell_
		noise = noise_
		amplitude = amplitude_
		low = low_
		whole = whole_

	## Lets go of the cores of cubes before z (they are not needed again, cubes going
	## in rising z).
	func forget_before(z: int) -> void:
		for c: Vector3i in _cores.keys():
			if c.z < z:
				_cores.erase(c)

	## The cube a whole-grid point is in, along one axis.
	func _cube_of(g: int, axis: int) -> int:
		return floori((low[axis] + g * cell) / CUBE + 1e-6)

	func _core(c: Vector3i) -> CaveField:
		if not _cores.has(c):
			var lo: Vector3i = CaveCellBaker._point_of(Vector3(c) * CUBE, low, cell).clamp(Vector3i.ZERO, whole)
			var hi: Vector3i = CaveCellBaker._point_of(Vector3(c + Vector3i.ONE) * CUBE, low, cell).clamp(Vector3i.ZERO, whole)
			_cores[c] = CaveField.sample_part(shapes, cell, noise, amplitude, low, lo, hi - lo, false, ground)
		return _cores[c]

	## The whole grid's points from pad_lo up to (not including) pad_hi.
	func padded(pad_lo: Vector3i, pad_hi: Vector3i) -> CaveField:
		var field := CaveField.new()
		field.cell = cell
		field.grid_origin = low
		field.offset = pad_lo
		field.origin = low + Vector3(pad_lo) * cell
		field.size = pad_hi - pad_lo
		# The runs of points along x each core gives a row: [core x, from, to) in whole-grid x.
		var runs: Array[Vector3i] = []
		var x: int = pad_lo.x
		while x < pad_hi.x:
			var cx: int = _cube_of(x, 0)
			var end: int = mini(CaveCellBaker._point_of(Vector3((cx + 1) * CUBE, 0, 0), low, cell).x, pad_hi.x)
			runs.append(Vector3i(cx, x, end))
			x = end
		var values := PackedFloat32Array()
		for gk: int in range(pad_lo.z, pad_hi.z):
			var cz: int = _cube_of(gk, 2)
			for gj: int in range(pad_lo.y, pad_hi.y):
				var cy: int = _cube_of(gj, 1)
				for run: Vector3i in runs:
					var core: CaveField = _core(Vector3i(run.x, cy, cz))
					var at: int = core.index(run.y - core.offset.x, gj - core.offset.y, gk - core.offset.z)
					values.append_array(core.values.slice(at, at + run.z - run.y))
		field.values = values
		return field
