class_name CaveSketch
extends RefCounted
## What the caves laid out by hand in code are drawn with (CaveDeeps, CaveChasm): rooms,
## passages, heaps and crystals put under a CaveRock as the nodes the cave editor makes.


static func add(rock: CaveRock, node: Node3D) -> void:
	rock.add_child(node)
	node.owner = rock


## A passage along the points, one width and height all along.
static func passage(what: String, wide: float, high: float, points: Array[Vector3], soft: float = 6.0) -> CavePassage:
	var way := CavePassage.new()
	way.name = what
	way.width = wide
	way.height = high
	way.curve = smooth_curve(points, false, soft)
	return way


## A passage given station by station: [x, y, z, width, height, floor's roundness, roof's
## roundness], the last two left out for a flat floor under a round arch.
static func way(rock: CaveRock, what: String, stations: Array[Array], rough: float = 0.6, soft: float = 7.0) -> CavePassage:
	var points: Array[Vector3] = []
	var widths := PackedFloat32Array()
	var heights := PackedFloat32Array()
	var floors := PackedFloat32Array()
	var roofs := PackedFloat32Array()
	for at: Array in stations:
		points.append(Vector3(at[0], at[1], at[2]))
		widths.append(at[3])
		heights.append(at[4])
		floors.append(at[5] if at.size() > 5 else 0.0)
		roofs.append(at[6] if at.size() > 6 else 1.0)
	var made: CavePassage = passage(what, 4.0, 4.0, points, soft)
	made.widths = widths
	made.heights = heights
	made.floors = floors
	made.roofs = roofs
	made.roughness = rough
	made.blend = 1.2
	add(rock, made)
	return made


## A river and the passage it runs in (CaveRiver), station by station down its course: [x, z, the
## water's height, width, depth, height of the air over it, the bed's roundness]; `carries`:
## cubic metres a second. Two stations within a few metres of each other, one much lower, are a fall.
## If they are the last two it falls free: straight down over the last one, a shaft so wide and so
## high (its depth 0), to the water that stands at its height.
static func river(rock: CaveRock, what: String, stations: Array[Array], carries: float, rough: float = 0.6) -> CaveRiver:
	var bed: Array[Array] = []
	var levels := PackedFloat32Array()
	for at: Array in stations:
		bed.append([at[0], at[2] - at[4], at[1], at[3], at[4] + at[5], at[6] if at.size() > 6 else 0.6])
		levels.append(at[2])
	var made: CavePassage = way(rock, what + "Bed", bed, rough)
	# At the lip and the foot of a fall it runs level, or its bed would rise before the lip.
	for n: int in range(1, stations.size()):
		if levels[n - 1] - levels[n] > CaveRiver.STEEP * Vector2(stations[n][0] - stations[n - 1][0], stations[n][1] - stations[n - 1][1]).length():
			for k: int in [n - 1, n]:
				var handle: Vector3 = made.curve.get_point_out(k) * Vector3(1, 0, 1)
				made.curve.set_point_in(k, -handle)
				made.curve.set_point_out(k, handle)
	var last: int = stations.size() - 1
	var drop: Vector3 = made.curve.get_point_position(last - 1) - made.curve.get_point_position(last)
	if drop.y > 2.0 * Vector2(drop.x, drop.z).length():  # level to over its foot, then down
		var back: Vector3 = made.curve.get_point_position(last - 2) - made.curve.get_point_position(last - 1)
		made.curve.set_point_in(last - 1, Vector3(back.x, 0.0, back.z) / 3.0)
		made.curve.set_point_out(last - 1, Vector3(-drop.x, 0.0, -drop.z))
		made.curve.set_point_in(last, Vector3(0.0, drop.y, 0.0))
	var water := CaveRiver.new()
	water.name = what
	water.bed = NodePath("../" + what + "Bed")
	water.levels = levels
	water.carries = carries
	water.position = Vector3(stations[0][0], levels[0], stations[0][1])
	add(rock, water)
	return water


## A room with this outline (x and z from its middle), domed: `walls` high at the walls, `high`
## over the middle.
static func room(rock: CaveRock, what: String, at: Vector3, outline: Array[Vector2], high: float, walls: float, rough: float = 1.3) -> CaveRoom:
	var made := CaveRoom.new()
	made.name = what
	made.position = at
	var points: Array[Vector3] = []
	for corner: Vector2 in outline:
		points.append(Vector3(corner.x, 0.0, corner.y))
	made.curve = smooth_curve(points, true)
	made.roof = CaveRoom.Roof.DOMED
	made.height = high
	made.wall_height = walls
	made.corner = 3.0
	made.roughness = rough
	made.blend = 1.5
	add(rock, made)
	return made


## A fallen block of rock, its size and how it is turned (degrees round x, y, z). Nothing about it is
## square: it is broken along uneven sides, its top leans, and a smaller piece of the next layer lies on
## it, broken along others. (Plain boxes looked too rectangular.)
static func block(rock: CaveRock, what: String, at: Vector3, size: Vector3, turn: Vector3) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(what)
	var lower: CaveChamber = _broken(rock, rng, what, at, size, turn)
	lower.top_slope = Vector2(rng.randf_range(-0.14, 0.14), rng.randf_range(-0.14, 0.14))
	lower.top_drop = size.y * rng.randf_range(0.1, 0.2)
	var share: float = rng.randf_range(0.55, 0.75)
	var layer := Vector3(size.x * share, size.y * 0.45, size.z * rng.randf_range(0.55, 0.8))
	var aside := Vector3((size.x - layer.x) * rng.randf_range(-0.4, 0.4), size.y * 0.42, (size.z - layer.z) * rng.randf_range(-0.4, 0.4))
	var upper: CaveChamber = _broken(rock, rng, what + "Top", at + lower.basis * aside, layer, turn + Vector3(rng.randf_range(-5, 5), rng.randf_range(-25, 25), rng.randf_range(-5, 5)))
	upper.top_slope = Vector2(rng.randf_range(-0.2, 0.2), rng.randf_range(-0.2, 0.2))
	upper.top_drop = layer.y * 0.25


## A hollow that a block broke out of, its edges as uneven.
static func scar(rock: CaveRock, what: String, at: Vector3, size: Vector3, turn: Vector3) -> CaveChamber:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(what)
	var made: CaveChamber = _broken(rock, rng, what, at, size, turn)
	made.fill = false
	return made


## A prism of rock with five to eight uneven sides, some long and straight, some short.
static func _broken(rock: CaveRock, rng: RandomNumberGenerator, what: String, at: Vector3, size: Vector3, turn: Vector3) -> CaveChamber:
	var made := CaveChamber.new()
	var sides: int = rng.randi_range(5, 8)
	var outline := PackedVector2Array()
	var start: float = rng.randf() * TAU
	for i: int in sides:
		var way: Vector2 = Vector2.from_angle(start + TAU * (i + rng.randf_range(-0.32, 0.32)) / sides)
		# Between the oval and the box round it, so that the block is as large as its size says.
		outline.append(way * lerpf(1.0, 1.0 / maxf(absf(way.x), absf(way.y)), 0.35) * rng.randf_range(0.8, 1.08))
	made.outline = outline
	made.name = what
	made.fill = true
	made.block = true
	made.position = at
	made.rotation_degrees = turn
	made.size = size
	made.corner = 0.6
	made.roughness = 0.5
	made.blend = 0.6
	add(rock, made)
	return made


## Rock standing on a floor: a heap one walks round or over, as high as `high`.
static func mound(rock: CaveRock, rng: RandomNumberGenerator, what: String, at: Vector3, reach: Vector2, high: float) -> void:
	var mound := CaveRoom.new()
	mound.name = what
	mound.fill = true
	mound.position = at + Vector3.DOWN
	mound.curve = uneven(rng, reach, 7, 0.2)
	mound.roof = CaveRoom.Roof.DOMED
	mound.height = high + 1.0
	mound.wall_height = 1.4
	mound.corner = 1.5
	mound.roughness = 0.9
	mound.blend = 1.5
	add(rock, mound)


## An outline of `count` points round the origin, each up to `share` nearer or further.
static func uneven(rng: RandomNumberGenerator, reach: Vector2, count: int, share: float) -> Curve3D:
	var points: Array[Vector3] = []
	var turn: float = rng.randf() * TAU
	for k: int in count:
		var angle: float = turn + (k + rng.randf_range(-0.25, 0.25)) * TAU / count
		var far: float = 1.0 + rng.randf_range(-share, share)
		points.append(Vector3(cos(angle) * reach.x, 0.0, sin(angle) * reach.y) * far)
	return smooth_curve(points, true)


## A curve through the points, rounded off between them (the higher `soft`, the sharper the
## bends); closed joins the last to the first.
static func smooth_curve(points: Array[Vector3], closed: bool = false, soft: float = 6.0) -> Curve3D:
	var curve := Curve3D.new()
	var count: int = points.size()
	for n: int in count:
		var before: Vector3 = points[(n - 1 + count) % count] if closed else points[maxi(n - 1, 0)]
		var after: Vector3 = points[(n + 1) % count] if closed else points[mini(n + 1, count - 1)]
		var handle: Vector3 = (after - before) / soft
		curve.add_point(points[n], -handle, handle)
	curve.closed = closed
	return curve


## Glowing crystals (CaveCrystal), each [a place in the air near it, the way to the rock it grows
## on, size], and a fourth, false, for one without a light of its own.
static func crystals(rock: CaveRock, list: Array[Array]) -> void:
	var number: int = 0
	for entry: Array in list:
		number += 1
		var crystal := CaveCrystal.new()
		crystal.name = "Crystal%d" % number
		var up: Vector3 = -(entry[1] as Vector3).normalized()
		var side: Vector3 = up.cross(Vector3.RIGHT if absf(up.x) < 0.8 else Vector3.BACK).normalized()
		crystal.transform = Transform3D(Basis(side, up, side.cross(up)), entry[0])
		crystal.size = entry[2]
		crystal.look_seed = number
		crystal.lit = entry.size() < 4 or entry[3]
		add(rock, crystal)


## Slabs of crust afloat on lava (CaveSlab), each [x, z, how long, how wide, how far turned (degrees)].
static func slabs(rock: CaveRock, level: float, list: Array[Array]) -> void:
	for n: int in list.size():
		var slab := CaveSlab.new()
		slab.name = "Slab%d" % (n + 1)
		slab.position = Vector3(list[n][0], level, list[n][1])
		slab.rotation_degrees = Vector3(0, list[n][4], 0)
		slab.size = Vector2(list[n][2], list[n][3])
		slab.look_seed = n + 1
		add(rock, slab)
