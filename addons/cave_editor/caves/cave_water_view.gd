@tool
class_name CaveWaterView
extends MeshInstance3D
## What the editor shows of a CaveWater: how far it reaches at its height, found in the
## shapes as they are drawn, before anything is baked; a CaveRiver as a band down its passage. After a bake what the
## bake poured is shown instead (CaveRock hands it over), for as long as neither the water nor the rock round it is
## changed. In the game there is none.
##
## Before a bake it is found on the level of the water only: where that goes on under rock and comes up again
## elsewhere, only the bake knows.

## Greener than the shapes it stands in.
const WATER := Color(0.0, 0.75, 0.7, 0.55)
const LAVA := Color(1.0, 0.45, 0.0, 0.85)
## Its shore, and that of water that finds none.
const SHORE := Color(0.75, 0.9, 1.0, 0.95)
const SHORE_LAVA := Color(1.0, 0.85, 0.4, 0.95)
const RUNS_OUT := Color(1.0, 0.15, 0.1, 0.95)
## What the bake poured is drawn less see-through by this.
const BAKED: float = 0.25
## The rock is looked at in points so far apart (metres), further apart where the water is large: no more than MOST
## points of it, TILE each way at a time.
const CELLS: Array[float] = [0.5, 1.0, 2.0, 4.0]
const MOST: int = 2500
const TILE: int = 12
## How far down its bed is looked for (metres), by this step.
const DOWN: float = 0.25
## A disc so large (metres) where the water is in the rock.
const DISC: float = 3.0
## It is found anew when the shapes within so far of it change (metres).
const NEAR: float = 6.0

## The groups this and the shapes' previews are in (CavePick, CaveRock.show_shapes).
const GROUP: StringName = &"cave_water_views"

## What the bake poured of it: {"mesh", "place" (in the cave's space), "by" (CaveWater.poured_by), "area", "deep",
## "spilled"}; empty: nothing. CaveRock's.
var bake: Dictionary = {}:
	set(value):
		bake = value
		fresh = true
## The bake is newly handed over, and is what the shapes are now.
var fresh: bool = false
## Of what is shown: how large it is (m2), how deep it is at the water's node (metres; 0: that is in the rock), whether
## it runs out past the water's reach, whether it is what the bake poured, and the box in the cave whose shapes it
## depends on.
var area: float = 0.0
var deep: float = 0.0
var spilled: bool = false
## A river's slowest and fastest in its middle (m/s); 0: it stands still.
var runs := Vector2.ZERO
var baked: bool = false
var region := AABB()
## It was found while the water was being moved, and has yet to be when it lies still.
var found_dragged: bool = false

## The rock, while the water is being dragged through it.
var _kept: Spread

static var _looks: Dictionary[Color, StandardMaterial3D] = {}


func _init() -> void:
	name = "View"
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_to_group(GROUP)


## Shows the water as it is now; `dragged`: it is being moved, and nothing else is.
func look(water: CaveWater, dragged: bool = false) -> void:
	if not dragged:
		_kept = null
	found_dragged = dragged
	var rock: CaveRock = water._cave()
	var place: Transform3D = CaveMap.to_rock(water, rock) if rock != null else water.transform
	var at: Vector3 = place.origin
	var found: Dictionary = {}
	baked = not bake.is_empty() and rock != null and same(bake["by"], water.poured_by())
	if baked:
		found = bake
		at = bake["place"]
	elif water is CaveRiver:
		found = (water as CaveRiver).band()
	elif rock != null:
		if _kept == null:
			_kept = Spread.new(rock)
		found = _kept.level_with(at, water.reach)
	if not dragged:
		_kept = null
	var tint: Color = LAVA if water.lava else WATER
	area = found.get("area", 0.0)
	deep = found.get("deep", 0.0)
	spilled = found.get("spilled", false)
	runs = found.get("runs", (water as CaveRiver).band().get("runs", Vector2.ZERO) if water is CaveRiver else Vector2.ZERO)
	if water.lava:
		runs *= CaveLava.FLOWS
	mesh = found.get("mesh")
	if mesh == null or mesh.get_surface_count() == 0:
		at = place.origin
		var disc := CylinderMesh.new()
		disc.top_radius = DISC
		disc.bottom_radius = DISC
		disc.height = 0.02
		mesh = disc
	transform = place.affine_inverse() * Transform3D(Basis.IDENTITY, at)
	region = AABB(at + mesh.get_aabb().position, mesh.get_aabb().size).expand(place.origin).grow(NEAR)
	for k: int in mesh.get_surface_count():
		var color: Color = tint
		if (mesh is ArrayMesh) and (mesh as ArrayMesh).surface_get_primitive_type(k) == Mesh.PRIMITIVE_LINES:
			color = RUNS_OUT if spilled else SHORE_LAVA if water.lava else SHORE
		elif baked:
			color.a += BAKED
		set_surface_override_material(k, _look_of(color))


## In words, for the 3D view.
func says() -> String:
	if area <= 0.0:
		return "in the rock"
	var said: String = "%.0f m²" % area
	if deep > 0.0:
		said = "%.1f m deep, %s" % [deep, said]
	if spilled:
		said += ", runs out"
	if runs.y > 0.0:
		said += ", %.1f m/s" % runs.y if runs.y - runs.x < 0.15 else ", %.1f to %.1f m/s" % [runs.x, runs.y]
	return said + (" (as baked)" if baked else "")


## Whether two lists of places are the same, but for what a scene's file rounds off.
static func same(one: PackedVector3Array, other: PackedVector3Array) -> bool:
	if one.size() != other.size():
		return false
	for k: int in one.size():
		if one[k].distance_to(other[k]) > 0.01:
			return false
	return true


static func _look_of(color: Color) -> StandardMaterial3D:
	if not _looks.has(color):
		_looks[color] = CaveField.preview_material(color)
	return _looks[color]


## What was poured of a river with what falls from its edge (WaterFall): one mesh.
static func with_fall(surface: Mesh, fall: Node3D) -> Mesh:
	var made := ArrayMesh.new()
	for k: int in surface.get_surface_count():
		made.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, surface.surface_get_arrays(k))
	# In the editor the baked one's script does not run: one that does draws the column.
	var other := WaterFall.new()
	for what: StringName in [&"to", &"way", &"leaves", &"wide", &"deep", &"carries"]:
		other.set(what, fall.get(what))
	var arrays: Array = other.column().surface_get_arrays(0)
	other.free()
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	for n: int in vertices.size():
		vertices[n] += fall.position
	arrays[Mesh.ARRAY_VERTEX] = vertices
	made.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return made


## A band as wide as the river along its course, round `at`, and a line down where it falls free: as Spread.level_with.
static func band(course: CaveRiverCourse, at: Vector3, lands: Vector3) -> Dictionary:
	var fill := PackedVector3Array()
	var shore := PackedVector3Array()
	var area_: float = 0.0
	var before: Array[Vector3] = []
	for k: int in course.points.size():
		var middle := Vector3(course.points[k].x, course.levels[k], course.points[k].y) - at
		var aside: Vector3 = Vector3(-course.ways[k].y, 0.0, course.ways[k].x) * course.halves[k]
		var now: Array[Vector3] = [middle - aside, middle + aside]
		if k > 0:
			fill.append_array([before[0], before[1], now[1], before[0], now[1], now[0]])
			shore.append_array([before[0], now[0], before[1], now[1]])
			area_ += CaveRiverCourse.STEP * 2.0 * course.halves[k]
		before = now
	if course.falls_off and lands != Vector3.INF:
		shore.append_array([Vector3(course.points[-1].x, course.levels[-1], course.points[-1].y) - at, lands - at])
	# In its middle, but for where it starts and ends.
	var paces: Array = Array(course.speeds.slice(3, -3) if course.speeds.size() > 8 else course.speeds)
	return {"mesh": _mesh(fill, shore), "area": area_, "deep": course.deeps[0], "spilled": false,
			"runs": Vector2(paces.min(), paces.max()) * CaveRiverCourse.MIDDLE}


static func _mesh(fill: PackedVector3Array, shore: PackedVector3Array) -> ArrayMesh:
	var made := ArrayMesh.new()
	for part: Array in [[fill, Mesh.PRIMITIVE_TRIANGLES], [shore, Mesh.PRIMITIVE_LINES]]:
		if not (part[0] as PackedVector3Array).is_empty():
			var arrays: Array = []
			arrays.resize(Mesh.ARRAY_MAX)
			arrays[Mesh.ARRAY_VERTEX] = part[0]
			made.add_surface_from_arrays(part[1], arrays)
	return made


## The air on one level of the cave, spread through from a point: the bake's own rock (CaveField.sample_part), a tile
## of points at a time, only where the water gets to.
class Spread:
	const WAYS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	const CORNERS: Array[Vector2i] = [Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1)]

	var shapes: Array = []
	## A box round each.
	var boxes: Array[AABB] = []
	var noise: FastNoiseLite
	var amplitude: float = 1.0
	var at: Vector3
	var reach: float
	var cell: float
	var spilled: bool = false
	var _prepared: Dictionary[int, bool] = {}
	## By tile: how far each of its points is in the rock (negative: in air), and at which height and how far apart.
	var _tiles: Dictionary[Vector2i, PackedFloat32Array] = {}
	var _tiles_of := Vector2.INF
	## Which of the CELLS was not too fine the last time: the next height begins with it.
	var _fits: int = 0
	## The points it has got to.
	var _wet: Dictionary[Vector2i, float] = {}

	func _init(rock: CaveRock) -> void:
		noise = CaveField.make_noise(rock.noise_seed, rock.noise_wavelength, rock.style)
		amplitude = CaveField.noise_amplitude(rock.style)
		for entry: Array in rock.shapes():
			shapes.append(entry)
			boxes.append(CaveMap.box_of(entry[0], entry[1]))

	## Where air is on the level of a point of the cave, reached from there, no further off than `far` each way: {"mesh"
	## (round that point), "area", "deep", "spilled"}; empty if the point is in the rock.
	func level_with(point: Vector3, far: float) -> Dictionary:
		at = point
		reach = far
		for n: int in range(_fits, CELLS.size()):
			cell = CELLS[n]
			_fits = n
			if fill():
				break
		return drawn()

	## The shapes that reach into a box, prepared.
	func _within(box: AABB) -> Array:
		var found: Array = []
		for n: int in shapes.size():
			if boxes[n].intersects(box):
				if not _prepared.has(n):
					_prepared[n] = true
					(shapes[n][0] as Object).prepare(shapes[n][1])
				found.append(shapes[n])
		return found

	func _value(point: Vector2i) -> float:
		var tile := Vector2i(floori(float(point.x) / TILE), floori(float(point.y) / TILE))
		if not _tiles.has(tile):
			var first: Vector2i = tile * TILE
			var box := AABB(Vector3(first.x * cell, at.y, first.y * cell), Vector3(TILE * cell, 0.0, TILE * cell)).grow(0.1)
			_tiles[tile] = CaveField.sample_part(_within(box), cell, noise, amplitude, Vector3(0.0, at.y, 0.0), Vector3i(first.x, 0, first.y),
					Vector3i(TILE, 1, TILE), false).values
		return _tiles[tile][point.x - tile.x * TILE + TILE * (point.y - tile.y * TILE)]

	## Spreads through the air; false if that is more than MOST points.
	func fill() -> bool:
		if _tiles_of != Vector2(at.y, cell):
			_tiles_of = Vector2(at.y, cell)
			_tiles.clear()
		_wet.clear()
		spilled = false
		var todo: Array[Vector2i] = []
		var first := Vector2i(floori(at.x / cell), floori(at.z / cell))
		for corner: Vector2i in CORNERS:
			var value: float = _value(first + corner)
			if value < 0.0:
				_wet[first + corner] = value
				todo.append(first + corner)
		while not todo.is_empty():
			var here: Vector2i = todo.pop_back()
			for way: Vector2i in WAYS:
				var to: Vector2i = here + way
				if _wet.has(to):
					continue
				if absf(to.x * cell - at.x) > reach or absf(to.y * cell - at.z) > reach:
					spilled = true
					continue
				var value: float = _value(to)
				if value < 0.0:
					_wet[to] = value
					todo.append(to)
			if _wet.size() > MOST:
				return false
		return true

	## How deep it is under the point.
	func _deep() -> float:
		var count: int = ceili(WaterPool.DEEPEST / DOWN) + 1
		var low := Vector3(at.x, at.y - (count - 1) * DOWN, at.z)
		var column: PackedFloat32Array = CaveField.sample_part(_within(AABB(low, Vector3(0.0, at.y - low.y, 0.0)).grow(0.1)), DOWN, noise, amplitude, low,
				Vector3i.ZERO, Vector3i(1, count, 1), false).values
		for k: int in range(count - 2, -1, -1):
			if column[k] >= 0.0:
				return (count - 1 - k - column[k] / maxf(column[k] - column[k + 1], 0.001)) * DOWN if column[k + 1] < 0.0 else 0.0
		return WaterPool.DEEPEST

	func drawn() -> Dictionary:
		if _wet.is_empty():
			return {}
		var filled := PackedVector3Array()
		var shore := PackedVector3Array()
		var area: float = 0.0
		var squares: Dictionary[Vector2i, bool] = {}
		for point: Vector2i in _wet:
			for corner: Vector2i in CORNERS:
				squares[point - corner] = true
		for square: Vector2i in squares:
			var values := PackedFloat32Array()
			for corner: Vector2i in CORNERS:
				var point: Vector2i = square + corner
				# Air it has not got to is behind rock: no water there.
				values.append(minf(_wet[point], -0.001) if _wet.has(point) else maxf(_value(point), 0.001))
			var edge := PackedVector3Array()
			var last_out := Vector3.INF  # where the shore was met going round
			var first_in := Vector3.INF
			for k: int in 4:
				var next: int = (k + 1) % 4
				var here: Vector3 = _place(square + CORNERS[k])
				if values[k] < 0.0:
					edge.append(here)
				if (values[k] < 0.0) != (values[next] < 0.0):
					var met: Vector3 = here.lerp(_place(square + CORNERS[next]), values[k] / (values[k] - values[next]))
					edge.append(met)
					if values[k] < 0.0:
						last_out = met
					elif last_out == Vector3.INF:
						first_in = met
					else:
						shore.append_array([last_out, met])
						last_out = Vector3.INF
			if last_out != Vector3.INF and first_in != Vector3.INF:
				shore.append_array([last_out, first_in])
			for k: int in range(1, edge.size() - 1):
				filled.append_array([edge[0], edge[k], edge[k + 1]])
				area += absf((edge[k] - edge[0]).cross(edge[k + 1] - edge[0]).y) * 0.5
		return {"mesh": CaveWaterView._mesh(filled, shore), "area": area, "deep": _deep(), "spilled": spilled}

	func _place(point: Vector2i) -> Vector3:
		return Vector3(point.x * cell - at.x, 0.0, point.y * cell - at.z)
