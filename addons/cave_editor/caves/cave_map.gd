class_name CaveMap
extends RefCounted
## The map of a drawn cave: one made of CavePaint, CaveRoom and
## CavePassage shapes under a CaveRock, any of them, none needed. Laid out as CaveLayout
## gives generated caves theirs, so cave_trial3 loads it and the walk, lighting and tour
## scenarios use it: the entrance, spawn on it, spots spread over the floors that can be
## walked to from it (the furthest first, and every room), a view from each spot and along
## each passage, and the teleport point at the deepest spot. In the CaveRock's space.
##
## The floors walked are nodes: each painted column's floor, each room's middle, and
## points every PASSAGE_STEP metres along each passage. Painted columns side by side join
## when their floors are within CLIMB and share CLEAR of air; a room joins the painted
## floors inside it; a passage joins its own points, the floors it runs over and the
## points of passages it meets.
##
## The entrance is the floor under the first Start marker; else the highest floor open to
## the sky (a painted column reaching it, a passage end at the grass); else the first port
## (CaveRock.ports); else the highest floor.

## Floors this close to each other count as one.
const CLIMB: float = 1.0
## Headroom two painted columns need between them to count as joined.
const CLEAR: float = 1.8
## Spacing of a passage's floor points, in metres.
const PASSAGE_STEP: float = 3.0
## A passage end this high or higher is at the grass: a way in.
const GRASS: float = -1.0

## Per floor: where it is (in the rock's space), its roof's height, whether it is rubble,
## level all round (a good spot: not a step's edge or a wall's foot), open to the sky.
var points: Array[Vector3] = []
var roofs := PackedFloat32Array()
var rubble: Array[bool] = []
var level: Array[bool] = []
var open: Array[bool] = []
var links: Array[Array] = []
## Each room's floor: [CaveRoom, its floor's index]; each passage's floors: [CavePassage,
## the first's index, past the last's].
var room_floors: Array[Array] = []
var passage_runs: Array[Array] = []


## Adds a floor; returns its index.
func add(point: Vector3, roof: float, is_rubble: bool = false, is_level: bool = false,
		is_open: bool = false) -> int:
	points.append(point)
	roofs.append(roof)
	rubble.append(is_rubble)
	level.append(is_level)
	open.append(is_open)
	links.append([])
	return points.size() - 1


func join(a: int, b: int) -> void:
	if a == b or links[a].has(b):
		return
	links[a].append(b)
	links[b].append(a)


## The map of the drawn cave under rock (empty if it has no floors).
static func build(rock: CaveRock) -> Dictionary:
	var map: CaveMap = floors(rock)
	if map.points.is_empty():
		return {}
	return map._lay_out(rock)


## The floors of the drawn cave under rock and how they join, without the layout (no
## entrance, spots or views yet).
static func floors(rock: CaveRock) -> CaveMap:
	var map := CaveMap.new()
	for paint: CavePaint in shapes_of(rock, "CavePaint"):
		paint.add_floors(map, to_rock(paint, rock).origin)
	var standing: Array[CavePillar] = pillars(rock)
	for room: CaveRoom in rooms(rock):
		var middle: Vector3 = room.middle_among(standing)
		var clear: float = room.clear_height() if standing.is_empty() else room.clear_height_at(middle)
		var own: int = map.add(middle, middle.y + clear, false, true)
		for n: int in map.points.size() - 1:
			var under: float = room.floor_under(map.points[n])
			if not is_nan(under) and absf(under - map.points[n].y) <= CLIMB:
				map.join(own, n)
		map.room_floors.append([room, own])
	var painted: int = map.points.size()
	var runs: Array[Vector2i] = []  # each passage's floors: first, past the last
	for passage: CavePassage in passages(rock):
		var first: int = map.points.size()
		map._add_passage(passage, to_rock(passage, rock), painted, map.room_floors)
		runs.append(Vector2i(first, map.points.size()))
		map.passage_runs.append([passage, first, map.points.size()])
	map._join_passages(runs)
	return map


## Adds a passage's floor points, joined one to the next and to the painted floors and
## rooms (the first `painted` floors) they lie on. A shaft has none, and what is at its two ends
## is not joined through it.
func _add_passage(passage: CavePassage, to_rock_space: Transform3D, painted: int, room_floors: Array[Array]) -> void:
	var curve: Curve3D = passage.curve
	var length: float = curve.get_baked_length()
	var count: int = maxi(1, ceili(length / PASSAGE_STEP))
	var last: int = -1
	for k: int in count + 1:
		var offset: float = length * k / count
		if passage.is_shaft_at(offset):
			last = -1
			continue
		var at: Vector3 = to_rock_space * curve.sample_baked(offset, true)
		var size: Vector2 = passage.size_at(offset)
		var own: int = add(at, at.y + size.y, false, false, (k == 0 or k == count) and at.y >= GRASS)
		if last >= 0:
			join(last, own)
		last = own
		# What it lies on: a painted floor within half a column, or a room.
		for n: int in painted:
			if Vector2(points[n].x - at.x, points[n].z - at.z).length() <= 1.5 and absf(points[n].y - at.y) <= CLIMB:
				join(own, n)
		for entry: Array in room_floors:
			var under: float = (entry[0] as CaveRoom).floor_under(at)
			if not is_nan(under) and absf(under - at.y) <= CLIMB:
				join(own, entry[1])


## Joins the points of different passages that meet: end to end (two caves joined at
## their ports) or one running into another.
func _join_passages(runs: Array[Vector2i]) -> void:
	for a: int in runs.size():
		for b: int in range(a + 1, runs.size()):
			for n: int in range(runs[a].x, runs[a].y):
				for m: int in range(runs[b].x, runs[b].y):
					if Vector2(points[n].x - points[m].x, points[n].z - points[m].z).length() <= PASSAGE_STEP \
							and absf(points[n].y - points[m].y) <= CLIMB:
						join(n, m)


func _lay_out(rock: CaveRock) -> Dictionary:
	var entrance: int = find_entrance(rock)
	if entrance < 0:
		push_warning("CaveMap %s: no way in (no Start marker, no air reaching the grass, no port)" % rock.name)
		entrance = 0
		for n: int in points.size():
			if points[n].y > points[entrance].y:
				entrance = n
	var walked: Array = hops_from(entrance)
	var hops: PackedInt32Array = walked[0]
	var queue: Array[int] = walked[1]
	var unreached: int = hops.count(-1)
	if unreached > 0:
		push_warning("CaveMap %s: %d floor(s) cannot be walked to from the entrance" % [rock.name, unreached])
	var start: Vector3 = _start(rock)
	# Spots: the floor furthest from the entrance, then again and again the floor furthest
	# from the entrance and every spot so far (by hops), preferring floors not rubble and
	# level all round, then any not rubble, then any. Then every room not chosen yet.
	var wanted: int = clampi(queue.size() / 25, 2, 8)
	var far := PackedInt32Array(hops)
	var chosen: Array[int] = []
	while chosen.size() < wanted:
		var best: int = -1
		for pass_number: int in 3:
			for n: int in queue:
				if far[n] <= 2 or (pass_number < 2 and rubble[n]) or (pass_number == 0 and not level[n]):
					continue
				if best < 0 or far[n] > far[best]:
					best = n
			if best >= 0:
				break
		if best < 0:
			break
		chosen.append(best)
		_spread(best, far)
	for entry: Array in room_floors:
		if hops[entry[1]] > 0 and not chosen.has(entry[1]):
			chosen.append(entry[1])
	var door: Vector3 = points[entrance]
	if start != Vector3.INF and Vector2(start.x - door.x, start.z - door.z).length() <= 2.0:
		door = Vector3(start.x, door.y, start.z)  # right under the marker
	var spots: Array[Dictionary] = []
	var views: Array[Dictionary] = []
	var deepest: Vector3 = door
	for n: int in chosen.size():
		var spot: Vector3 = points[chosen[n]]
		spots.append({"name": "spot %d" % (n + 1), "floor": spot})
		var onward: Vector3 = ((spot - door) * Vector3(1, 0, 1)).normalized()
		views.append({"name": "spot%d" % (n + 1), "eye": spot + Vector3.UP * 1.7 - onward * 2.0,
				"target": spot + onward * 8.0 + Vector3.UP * 1.0, "floor": spot, "check": ""})
		if spot.y < deepest.y:
			deepest = spot
	views.append_array(passage_views(rock))
	var seed_value: int = 0
	for paint: CavePaint in shapes_of(rock, "CavePaint"):
		seed_value = paint.detail_seed
		break
	return {
		"spawn": door + Vector3.UP * 0.1, "entrance": door, "rooms": [], "deepest": 0,
		"spots": spots, "views": views, "pieces": [{"type": "paint", "size": ""}], "teleport": deepest,
		"recipe": "paint", "seed": seed_value, "style": "rough",
	}


## Where the cave is entered: the first Start marker, else the first port if no floor is
## open to the sky; Vector3.INF for neither.
func _start(rock: CaveRock) -> Vector3:
	var markers: PackedVector3Array = rock.start_markers()
	if not markers.is_empty():
		return markers[0]
	if open.has(true):
		return Vector3.INF
	var ports: Array[Dictionary] = rock.ports()
	return ports[0]["position"] if not ports.is_empty() else Vector3.INF


## The entrance floor: the floor under the first Start marker; else the highest floor
## open to the sky; else the floor at the first port; -1 for none. quiet: no warning
## when the start is not over a floor.
func find_entrance(rock: CaveRock, quiet: bool = false) -> int:
	var start: Vector3 = _start(rock)
	if start != Vector3.INF:
		return _floor_near(start, quiet)
	var entrance: int = -1
	for n: int in points.size():
		if open[n] and (entrance < 0 or points[n].y > points[entrance].y):
			entrance = n
	return entrance


## [hops from the entrance to each floor (-1 where it cannot be walked to), the floors
## reached in the order reached].
func hops_from(entrance: int) -> Array:
	var hops := PackedInt32Array()
	hops.resize(points.size())
	hops.fill(-1)
	hops[entrance] = 0
	var queue: Array[int] = [entrance]
	var head: int = 0
	while head < queue.size():
		var n: int = queue[head]
		head += 1
		for m: int in links[n]:
			if hops[m] < 0:
				hops[m] = hops[n] + 1
				queue.append(m)
	return [hops, queue]


## The floor under a point (the highest within 2 m across and not more than half a metre
## over it), else the nearest.
func _floor_near(at: Vector3, quiet: bool = false) -> int:
	var under: int = -1
	for n: int in points.size():
		if Vector2(points[n].x - at.x, points[n].z - at.z).length() <= 2.0 and points[n].y <= at.y + 0.5 \
				and (under < 0 or points[n].y > points[under].y):
			under = n
	if under >= 0:
		return under
	if not quiet:
		push_warning("CaveMap: %s is not over a floor; starting at the nearest" % at)
	for n: int in points.size():
		if under < 0 or points[n].distance_to(at) < points[under].distance_to(at):
			under = n
	return under


## Lowers far (hops from the entrance and the spots so far) round a new spot.
func _spread(from: int, far: PackedInt32Array) -> void:
	far[from] = 0
	var queue: Array[int] = [from]
	var head: int = 0
	while head < queue.size():
		var n: int = queue[head]
		head += 1
		for m: int in links[n]:
			if far[m] > far[n] + 1:
				far[m] = far[n] + 1
				queue.append(m)


## A view from halfway along each CavePassage under the rock, looking along it.
static func passage_views(rock: CaveRock) -> Array[Dictionary]:
	var views: Array[Dictionary] = []
	for passage: CavePassage in passages(rock):
		var curve: Curve3D = passage.curve
		var to_rock_space: Transform3D = to_rock(passage, rock)
		var half: float = curve.get_baked_length() * 0.5
		var floor_at: Vector3 = to_rock_space * curve.sample_baked(half, true)
		var onward: Vector3 = ((to_rock_space * curve.sample_baked(half + 1.0, true) - floor_at) * Vector3(1, 0, 1)).normalized()
		views.append({"name": passage.name.to_snake_case(), "eye": floor_at + Vector3.UP * 1.6 - onward * 2.0,
				"target": to_rock_space * curve.sample_baked(minf(half + 8.0, half * 2.0), true) + Vector3.UP * 1.2,
				"floor": floor_at, "check": ""})
	return views


## The nodes of a class under the rock, in tree order, leaving out rock put back (fill).
static func shapes_of(rock: CaveRock, type: String) -> Array[Node]:
	var found: Array[Node] = []
	for node: Node in rock.find_children("*", type, true, false):
		if node.get("fill") != true:  # rock put back (a cliff, a pillar): not a place in the cave
			found.append(node)
	return found


## The CavePillars under the rock that stand in a room, prepared.
static func pillars(rock: CaveRock) -> Array[CavePillar]:
	var found: Array[CavePillar] = []
	for node: Node in rock.find_children("*", "CavePillar", true, false):
		var pillar := node as CavePillar
		pillar.rooms = []
		pillar.prepare(to_rock(pillar, rock))
		if pillar.stands():
			found.append(pillar)
	return found


## The CavePassages under the rock with a curve of two points or more. Those that are
## only a bridge or a column (no tunnel) are left out unless asked for.
static func passages(rock: CaveRock, bridges_too: bool = false) -> Array[CavePassage]:
	var found: Array[CavePassage] = []
	for node: Node in shapes_of(rock, "CavePassage"):
		var curve: Curve3D = (node as CavePassage).curve
		if not bridges_too and (node as CavePassage).bridge == CavePassage.Bridge.ONLY:
			continue
		if curve != null and curve.point_count >= 2:
			found.append(node)
	return found


## The CaveRooms under the rock with an outline, prepared in its space.
static func rooms(rock: CaveRock) -> Array[CaveRoom]:
	var found: Array[CaveRoom] = []
	for node: Node in shapes_of(rock, "CaveRoom"):
		var room := node as CaveRoom
		room.prepare(to_rock(room, rock))
		if not room.outline().is_empty():
			found.append(room)
	return found


## A node's transform in the rock's space (works out of the tree).
static func to_rock(node: Node, rock: CaveRock) -> Transform3D:
	var to_rock_space: Transform3D = Transform3D.IDENTITY
	while node != rock and node is Node3D:
		to_rock_space = (node as Node3D).transform * to_rock_space
		node = node.get_parent()
	return to_rock_space


## A box that a shape is in for certain, in the rock's space, found without preparing a room or a passage (their
## bounds() need that, which takes a while in a large cave).
static func box_of(shape: Object, place: Transform3D) -> AABB:
	if shape is CavePassage.Deck:
		return box_of((shape as CavePassage.Deck).passage, place).grow((shape as CavePassage.Deck).passage.bridge_thickness)
	if not (shape is CaveRoom or shape is CavePassage) or (shape as Path3D).curve == null or (shape as Path3D).curve.point_count == 0:
		shape.prepare(place)
		return shape.bounds(place)
	var curve: Curve3D = (shape as Path3D).curve
	var box := AABB(curve.get_point_position(0), Vector3.ZERO)
	for n: int in curve.point_count:
		for off: Vector3 in [Vector3.ZERO, curve.get_point_in(n), curve.get_point_out(n)]:
			box = box.expand(curve.get_point_position(n) + off)
	if shape is CavePassage:
		var passage := shape as CavePassage
		box = box.grow(1.5 * _largest([passage.width, passage.height], passage.widths + passage.heights))
	else:
		var room := shape as CaveRoom
		var floors: float = _largest([room.floor_middle, room.floor_swells], room.floor_heights)
		var high: float = _largest([room.height, room.wall_height], room.wall_heights) + floors
		var aside: float = room.unevenness + _largest([room.undercut], room.undercuts) + high * tan(deg_to_rad(minf(_largest([room.lean], room.leans), 60.0)))
		for channel: CaveChannel in room.channels():
			floors = maxf(floors, channel.depth)
		box.position -= Vector3(aside, floors + 0.5, aside)
		box.size += Vector3(2.0 * aside, high + floors + 0.5, 2.0 * aside)
	return place * box.grow(CaveForm.margin_of(shape) + 1.0)


## The largest of these, whichever way; a point's own value that is not set is left out.
static func _largest(values: Array[float], of_points: PackedFloat32Array) -> float:
	var most: float = 0.0
	for value: float in values:
		most = maxf(most, absf(value))
	for value: float in of_points:
		if is_finite(value):
			most = maxf(most, absf(value))
	return most


## Gives a room or passage its own copy of its curve if another curve shape in the same
## cave (or scene) uses the same one: Godot's duplicate (Ctrl+D) and copy and paste share
## the Curve3D, so editing one changed both. Returns whether it copied.
static func own_curve(path: Path3D) -> bool:
	if path.curve == null:
		return false
	var top: Node = path.get_parent()
	while top != null and not top is CaveRock:
		top = top.get_parent()
	if top == null and path.is_inside_tree():
		top = path.get_tree().edited_scene_root
	if top == null:
		return false
	for node: Node in top.find_children("*", "Path3D", true, false):
		if node != path and (node as Path3D).curve == path.curve:
			path.curve = path.curve.duplicate() as Curve3D
			return true
	return false


## Moves the ends of the rock's passages that `held` (a point in the rock's space) says
## were inside a moved room or paint group by `shift` (in the rock's space), turning their
## handles; passages inside `moving` (the room itself) are left alone. Returns how many
## ends moved.
##
## An end whose joins are recorded (CavePassage.joins) goes only if it is joined to
## `moving`: a room passing over another room's passage end does not take it. One not
## recorded (out of the editor) goes if `held` says it was inside.
static func carry_ends(rock: CaveRock, held: Callable, shift: Transform3D, moving: Node = null) -> int:
	var moved: int = 0
	carrying += 1
	for node: Node in rock.find_children("*", "CavePassage", true, false):
		var passage := node as CavePassage
		if passage.curve == null or passage.curve.point_count < 2 \
				or (moving != null and moving.is_ancestor_of(passage)):
			continue
		var to_passage: Transform3D = to_rock(passage, rock)
		var from_rock: Transform3D = to_passage.affine_inverse()
		var last: int = passage.curve.point_count - 1
		for end: int in [0, last]:
			var at: Vector3 = to_passage * passage.curve.get_point_position(end)
			var which: int = 0 if end == 0 else 1
			if passage.has_joins() and not passage.join_lost(which):
				if moving == null or passage.joined_to(which) != moving:
					continue
			elif not held.call(at):
				continue
			passage.curve.set_point_position(end, from_rock * (shift * at))
			var turn: Basis = from_rock.basis * shift.basis * to_passage.basis
			passage.curve.set_point_in(end, turn * passage.curve.get_point_in(end))
			passage.curve.set_point_out(end, turn * passage.curve.get_point_out(end))
			moved += 1
	carrying -= 1
	return moved


## Above 0 while a shape is carrying passage ends: the curve changes that makes are not
## somebody placing the ends, so they do not join them anew.
static var carrying: int = 0


## What a passage end at a point (in the rock's space) is inside, to join it to: a room,
## a paint group, or another passage (along it, not at its ends; CavePassage.holds_branch);
## null for none.
static func holder_at(rock: CaveRock, at: Vector3, own: CavePassage) -> Node:
	for room: Node in shapes_of(rock, "CaveRoom"):
		if (room as CaveRoom).holds(to_rock(room, rock).affine_inverse() * at):
			return room
	for paint: Node in shapes_of(rock, "CavePaint"):
		if (paint as CavePaint).has_air_at(to_rock(paint, rock).affine_inverse() * at):
			return paint
	for other: Node in shapes_of(rock, "CavePassage"):
		var passage := other as CavePassage
		if passage != own and passage.curve != null and passage.curve.point_count >= 2 \
				and passage.holds_branch(to_rock(passage, rock).affine_inverse() * at):
			return passage
	return null
