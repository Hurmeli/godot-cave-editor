class_name CaveFit
extends RefCounted
## Fits a passage's end to the room it ends in. The cave editor does it when an end is let
## go of in a room, or near one's wall, and keeps an end that fits so when the room or the passage is changed.
##
## - The end is INSIDE the wall, at the floor's height there, and the passage's last stretch is level: a point is put
##   LEVEL before the wall if it slopes.
## - A corridor to a built room meets the wall squarely: it is moved aside a little if that does it, or bends before
##   the wall, at a point put there. It keeps clear of the room's corners, and is no higher than the room by the wall.
## - What was drawn further into a built room is taken away. In a natural one an end is left where it is, if the
##   passage comes in at the floor's height.
##
## Shafts, and ends in painted rooms or in other passages, are left as they are.

## All in metres. How far within the wall an end is; how far outside it, and over or under the room, one is still taken for its.
const INSIDE: float = 0.5
const OUTSIDE: float = 2.0
const HIGH: float = 3.0
## A corridor goes so far aside to be straight, rather than bend.
const ASIDE: float = 1.0
## The level stretch before a wall, and what a floor may be off without one.
const LEVEL: float = 1.0
const OFF: float = 0.05
const OFF_NATURAL: float = 0.15
## Wall left between a corridor and a room's corner, where there is room for it.
const JAMB: float = 0.5
## The last stretch before a bend is as long as the corridor is wide, but at least this; a point no further off than
## SPARE more is moved, and no other put beside it.
const REACH: float = 2.0
const SPARE: float = 1.5
## It bends by no more than this to meet the wall squarely.
const TURNS: float = deg_to_rad(60.0)
const SAME: float = 0.005


## One of a passage's points on its way from the end: where it is (in the room's space), its handles towards the end
## and away from it, and its own values (CavePassage.LISTS).
class Knot:
	var at: Vector3
	var back: Vector3
	var on: Vector3
	var own: PackedFloat32Array


## Where a passage comes through a room's wall: the wall from one corner to the next, which way is out, where along it.
class Wall:
	var from: Vector2
	var way: Vector2
	var out: Vector2
	var long: float
	var along: float
	## How far from the passage's end that is, along its curve.
	var off: float

	func at(t: float, outside: float) -> Vector2:
		return from + way * t + out * outside


## The room a passage's end (0 the first, 1 the last) is in or next to; null for none.
static func room_of(rock: CaveRock, passage: CavePassage, which: int) -> CaveRoom:
	if passage.curve == null or passage.curve.point_count < 2 or passage.ends_as_shaft(which):
		return null
	var at: Vector3 = CaveMap.to_rock(passage, rock) * passage.curve.get_point_position(0 if which == 0 else passage.curve.point_count - 1)
	var held: bool = false  # by what is no room
	var best: float = INF
	var found: CaveRoom = null
	for node: Node in CaveMap.shapes_of(rock, "CaveRoom"):
		var room := node as CaveRoom
		var p: Vector3 = CaveMap.to_rock(room, rock).affine_inverse() * at
		var outline: PackedVector2Array = room.outline()
		if outline.is_empty() or room.fill:
			continue
		var outside: float = CaveRoom.polygon_distance(Vector2(p.x, p.z), outline)
		if outside > OUTSIDE:
			continue
		room.prepare(Transform3D.IDENTITY, CaveRoom.PREVIEW_LATTICE, CaveRoom.PREVIEW_REACH)
		var floor_y: float = room.floor_at(Vector2(p.x, p.z))
		var over: float = maxf(maxf(floor_y - p.y, p.y - maxf(room.height, floor_y)), 0.0)
		if over > HIGH or maxf(outside, 0.0) + over >= best:
			continue
		if outside > 0.0 and not held:
			var holder: Node = CaveMap.holder_at(rock, at, passage)
			held = holder != null and not holder is CaveRoom
		if outside > 0.0 and held:
			continue
		best = maxf(outside, 0.0) + over
		found = room
	return found


## The passage (CavePassage.shape_state) with that end fitted to the room it is in, the same if it fits as it is; []
## if it is in none. `step`: the grid's, for where a corridor that bends meets the wall.
static func fitted(rock: CaveRock, passage: CavePassage, which: int, step: float = 0.0) -> Array:
	var room: CaveRoom = room_of(rock, passage, which)
	if room == null:
		return []
	var to_room: Transform3D = CaveMap.to_rock(room, rock).affine_inverse() * CaveMap.to_rock(passage, rock)
	var wall: Wall = wall_met(passage, which, to_room, room.outline())
	if wall == null:
		return []
	var before: Array = passage.shape_state()
	var knots: Array[Knot] = _knots(passage, which, to_room)
	var inside: Array[Knot] = []  # those in the room, the end itself first
	while knots.size() > 1 and (inside.is_empty() or _off(passage, which, inside.size()) < wall.off + SAME):
		inside.append(knots.pop_front())
	if knots.is_empty():
		return []
	if CaveForm.of(passage) == CaveForm.Kind.BUILT and CaveForm.of(room) == CaveForm.Kind.BUILT:
		_fit_built(passage, room, inside[0], knots, wall, CaveMap.to_rock(room, rock), step)
		inside.resize(1)
	else:
		_fit_natural(passage, which, room, inside, knots, wall, to_room)
	var all: Array[Knot] = inside + knots
	return _state(all, which, to_room.affine_inverse(), before)


## Is a passage so already?
static func is_so(passage: CavePassage, state: Array) -> bool:
	var now: Array = passage.shape_state()
	for k: int in now.size():
		if now[k].size() != state[k].size():
			return false
		for n: int in now[k].size():
			if now[k] is PackedVector3Array and (now[k][n] as Vector3).distance_to(state[k][n]) > SAME:
				return false
			if now[k] is PackedFloat32Array and absf(now[k][n] - state[k][n]) > SAME:
				return false
	return true


static func _fit_built(passage: CavePassage, room: CaveRoom, end: Knot, knots: Array[Knot], wall: Wall, to_rock: Transform3D, step: float) -> void:
	var half: float = _value(passage, end, 0) * 0.5
	var next: Knot = knots[0]
	var free: bool = knots.size() > 1  # the next one is not the other end
	var from := Vector2(next.at.x, next.at.z) - wall.from
	var beside: float = from.dot(wall.way)
	var far: float = from.dot(wall.out)
	var t: float = wall.along
	if absf(beside - t) <= ASIDE:
		t = beside
	t = _clear_of_corners(t, half, wall.long)
	var bends: bool = false
	var askew: bool = far < SAME
	if not askew and absf(beside - t) > SAME:
		var reach: float = maxf(half * 2.0, REACH)
		if step > 0.0:
			t = _clear_of_corners(_along_grid(wall, t, to_rock, step), half, wall.long)
		if far <= reach + SPARE:
			if free:
				var aside: Vector2 = wall.at(t, far)
				next.at = Vector3(aside.x, next.at.y, aside.y)
			else:
				askew = true
		elif atan2(absf(beside - t), far - reach) <= TURNS:
			bends = true
			var turn := Knot.new()
			var there: Vector2 = wall.at(t, reach)
			turn.at = Vector3(there.x, 0.0, there.y)
			knots.push_front(turn)
		else:
			askew = true
	var into: Vector2 = -wall.out * INSIDE
	if askew:
		t = wall.along
		var line: Vector2 = wall.at(t, 0.0) - Vector2(next.at.x, next.at.z)
		into = line.normalized() * INSIDE / maxf(-line.normalized().dot(wall.out), 0.3)
	var to: Vector2 = wall.at(t, 0.0) + into
	end.at = Vector3(to.x, room.floor_at(to), to.y)
	end.back = Vector3.ZERO
	end.on = Vector3.ZERO
	var by_wall: Vector2 = wall.at(t, -0.1)
	var level: float = room.floor_at(by_wall)
	var high: float = room.ceiling_at(by_wall) - level
	if high > 1.0 and _value(passage, end, 1) > high + SAME:
		end.own[1] = high
	if bends:
		knots[0].at.y = level
		knots[0].own = _size_of(end)
	else:
		_level_before(end, knots, free, wall.at(t, 0.0), level, OFF)


static func _fit_natural(passage: CavePassage, which: int, room: CaveRoom, inside: Array[Knot], knots: Array[Knot], wall: Wall, to_room: Transform3D) -> void:
	var end: Knot = inside[0]
	var at := Vector2(end.at.x, end.at.z)
	var met: Vector2 = wall.at(wall.along, 0.0)
	var level: float = room.floor_at(wall.at(wall.along, -0.1))
	var length: float = passage.curve.get_baked_length()
	var comes_in: float = (to_room * passage.curve.sample_baked(wall.off if which == 0 else length - wall.off, true)).y
	var deep: float = -CaveRoom.polygon_distance(at, room.outline())
	var level_there: bool = absf(comes_in - level) <= OFF_NATURAL
	if deep >= INSIDE - SAME and level_there:
		for knot: Knot in inside:
			knot.at.y = room.floor_at(Vector2(knot.at.x, knot.at.z))
		return
	inside.resize(1)
	if deep < INSIDE - SAME or at.distance_to(met) > INSIDE * 2.0:
		var line: Vector2 = met - Vector2(knots[0].at.x, knots[0].at.z)
		var into: Vector2 = -wall.out if line.length() < SAME or -line.normalized().dot(wall.out) < 0.3 else line.normalized()
		at = met + into * INSIDE / maxf(-into.dot(wall.out), 0.3)
	end.at = Vector3(at.x, room.floor_at(at), at.y)
	end.back.y = 0.0
	end.on.y = 0.0
	_level_before(end, knots, knots.size() > 1, met, level, OFF_NATURAL)


## Has the passage's last stretch before a wall level: the next point, if it is near, or one put there.
static func _level_before(end: Knot, knots: Array[Knot], free: bool, met: Vector2, level: float, off: float) -> void:
	var next: Knot = knots[0]
	var line: Vector2 = Vector2(next.at.x, next.at.z) - met
	if absf(next.at.y - level) <= off:
		return
	if line.length() > LEVEL * 2.0:
		var stays := Knot.new()
		var there: Vector2 = met + line.normalized() * LEVEL
		stays.at = Vector3(there.x, level, there.y)
		stays.own = _size_of(end)
		if end.on != Vector3.ZERO:  # a curve goes on as one
			stays.back = -Vector3(line.x, 0.0, line.y).normalized() * LEVEL * 0.4
			stays.on = -stays.back * minf(end.on.length() / (LEVEL * 0.4), (line.length() - LEVEL) * 0.4 / (LEVEL * 0.4))
			end.on = end.on.normalized() * minf(end.on.length(), LEVEL * 0.4)
		knots.push_front(stays)
	elif free:
		next.at.y = level
		next.back.y = 0.0
		next.on.y = 0.0


## A point's own values for another beside it: its size and roundness, not its frame.
static func _size_of(knot: Knot) -> PackedFloat32Array:
	var own: PackedFloat32Array = knot.own.duplicate()
	own[CavePassage.FRAMED] = 0.0
	return own


static func _clear_of_corners(t: float, half: float, long: float) -> float:
	if long >= 2.0 * (half + JAMB):
		return clampf(t, half + JAMB, long - half - JAMB)
	return long * 0.5 if long >= 2.0 * half else t


## A place along a wall that is along the cave's grid, on it.
static func _along_grid(wall: Wall, t: float, to_rock: Transform3D, step: float) -> float:
	var way: Vector3 = to_rock.basis * Vector3(wall.way.x, 0.0, wall.way.y)
	var axis: int = way.abs().max_axis_index()
	if absf(way[axis]) < 0.999:
		return t
	var at: float = (to_rock * Vector3(wall.from.x, 0.0, wall.from.y))[axis]
	return (snappedf(at + way[axis] * t, step) - at) / way[axis]


## Where the passage, followed from its end, comes out through the room's outline; for an end outside it, the
## nearest place on that. Null: it stays inside.
static func wall_met(passage: CavePassage, which: int, to_room: Transform3D, outline: PackedVector2Array) -> Wall:
	var length: float = passage.curve.get_baked_length()
	var steps: int = maxi(1, ceili(length / 0.25))
	var met := Vector2.INF
	var off: float = 0.0
	var last := Vector2.ZERO
	var deep: float = 0.0
	for k: int in steps + 1:
		var along: float = length * k / steps
		var p: Vector3 = to_room * passage.curve.sample_baked(along if which == 0 else length - along, true)
		var q := Vector2(p.x, p.z)
		var outside: float = CaveRoom.polygon_distance(q, outline)
		if outside > 0.0:
			met = q if k == 0 else last.lerp(q, deep / (deep - outside))
			off = 0.0 if k == 0 else length * (k - 1 + deep / (deep - outside)) / steps
			break
		last = q
		deep = outside
	if not met.is_finite():
		return null
	var best: float = INF
	var side: int = 0
	for n: int in outline.size():
		var far: float = met.distance_to(Geometry2D.get_closest_point_to_segment(met, outline[n], outline[(n + 1) % outline.size()]))
		if far < best:
			best = far
			side = n
	# The whole of a straight wall, past points that do not turn it.
	var count: int = outline.size()
	var way: Vector2 = (outline[(side + 1) % count] - outline[side]).normalized()
	var first: int = side
	var after: int = side + 1
	while after - first < count and way.dot((outline[posmod(first, count)] - outline[posmod(first - 1, count)]).normalized()) > 0.9999:
		first -= 1
	while after - first < count and way.dot((outline[posmod(after + 1, count)] - outline[posmod(after, count)]).normalized()) > 0.9999:
		after += 1
	var wall := Wall.new()
	wall.from = outline[posmod(first, count)]
	wall.way = way
	wall.long = wall.from.distance_to(outline[posmod(after, count)])
	wall.along = clampf((met - wall.from).dot(way), 0.0, wall.long)
	wall.out = way.orthogonal()
	if CaveRoom.polygon_distance(outline[side].lerp(outline[(side + 1) % count], 0.5) + wall.out * 0.02, outline) < 0.0:
		wall.out = -wall.out
	wall.off = off
	return wall


static func _knots(passage: CavePassage, which: int, to_room: Transform3D) -> Array[Knot]:
	var found: Array[Knot] = []
	for k: int in passage.curve.point_count:
		var n: int = k if which == 0 else passage.curve.point_count - 1 - k
		var knot := Knot.new()
		knot.at = to_room * passage.curve.get_point_position(n)
		knot.back = to_room.basis * (passage.curve.get_point_in(n) if which == 0 else passage.curve.get_point_out(n))
		knot.on = to_room.basis * (passage.curve.get_point_out(n) if which == 0 else passage.curve.get_point_in(n))
		for list: int in CavePassage.LISTS.size():
			var values: PackedFloat32Array = passage.get(CavePassage.LISTS[list])
			knot.own.append(values[n] if n < values.size() else CavePassage._unset(list))
		found.append(knot)
	return found


## How far along the curve the k-th point from the end is from it.
static func _off(passage: CavePassage, which: int, k: int) -> float:
	var n: int = k if which == 0 else passage.curve.point_count - 1 - k
	var along: float = passage.curve.get_closest_offset(passage.curve.get_point_position(n))
	return along if which == 0 else passage.curve.get_baked_length() - along


static func _value(passage: CavePassage, knot: Knot, list: int) -> float:
	return knot.own[list] if knot.own[list] > CavePassage._unset(list) else [passage.width, passage.height][list] as float


static func _state(knots: Array[Knot], which: int, from_room: Transform3D, before: Array) -> Array:
	var state: Array = [PackedVector3Array(), PackedVector3Array(), PackedVector3Array()]
	var lists: Array[PackedFloat32Array] = []
	for list: int in CavePassage.LISTS.size():
		lists.append(PackedFloat32Array())
	for k: int in knots.size():
		var knot: Knot = knots[k if which == 0 else knots.size() - 1 - k]
		state[0].append(from_room * knot.at)
		state[1].append(from_room.basis * (knot.back if which == 0 else knot.on))
		state[2].append(from_room.basis * (knot.on if which == 0 else knot.back))
		for list: int in lists.size():
			lists[list].append(knot.own[list])
	for list: int in lists.size():
		var unset: float = CavePassage._unset(list)
		var any: bool = Array(lists[list]).any(func(value: float) -> bool: return value > unset)
		# A list that was empty stays so, for a scene that is as it was.
		state.append(lists[list] if any or not (before[3 + list] as PackedFloat32Array).is_empty() else PackedFloat32Array())
	return state
