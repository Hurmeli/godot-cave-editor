class_name CaveCrystalFit
extends RefCounted
## What the baked rock round a glowing crystal (CaveCrystal) leaves room for (or one stands mostly inside a boulder, or
## comes out of the top of a bridge feet first; large ones may block a passage). For the bakes: left() takes out the
## crystals of a cluster that would be in the rock, warnings() says what is wrong with the place, for whoever put it
## there.

## A crystal stands in the air if no more than one of these places on it is in rock: shares of its length,
## the last three across its shoulder too.
const LOOKED_AT: Array[float] = [0.4, 0.6, 0.8, 0.97]
## Its foot is made longer by up to so much until all of its cut-off end is in the rock.
const DEEPER: Array[float] = [1.0, 1.5, 2.2]
## Rock thinner than this behind one is a bridge, or near enough (metres), and by this much more for its size.
const THIN: float = 2.0
const THIN_BY_SIZE: float = 0.3
## A bridge (CavePassage) ends this far from its line, over its own width and thickness; steeper, it is a pillar.
const BY_A_BRIDGE: float = 0.5
const PILLAR_STEEP: float = 0.7
## Clusters this near each other (metres) should not differ more in size than this.
const NEAR: float = 4.0
const UNLIKE: float = 2.0
## The way past one is looked for on a grid this fine (metres), so far round it besides its size, for
## a body this wide and high, that steps up and down so much.
const GRID: float = 0.4
const ROUND: float = 6.0
const BODY: float = 0.4
const HEIGHT: float = 1.75
const STEP: float = 0.5
const STEEP: float = 0.64  # the ground's normal's y there: 50 degrees
## A piece of floor cut off by a crystal counts from this many squares of the grid on (2 square metres).
const CUT_OFF: int = 12
## Rock is looked for this far, to tell which side of it a place is on.
const FAR: float = 40.0

var _faces: Array[PackedVector3Array] = []
var _rocks: Array[TriangleMesh] = []
var _boxes: Array[AABB] = []


static func of(faces: PackedVector3Array) -> CaveCrystalFit:
	var fit := CaveCrystalFit.new()
	var rock := TriangleMesh.new()
	rock.create_from_faces(faces)
	var box := AABB(faces[0], Vector3.ZERO)
	for at: Vector3 in faces:
		box = box.expand(at)
	fit.add(faces, rock, box)
	return fit


## The bake's word on a crystal's place.
static func say(rock: CaveRock, crystal: CaveCrystal, wrong: PackedStringArray) -> void:
	for what: String in wrong:
		push_warning("[cave bake] %s: %s %s" % [rock.name, crystal.name, what])
		print("[cave bake] %s: %s (%.1f m, at %s) %s" % [rock.name, crystal.name, crystal.size, crystal.position.snappedf(0.1), what])


## Triangles of the rock (the cave's space): a cave's cubes, or all of it.
func add(faces: PackedVector3Array, rock: TriangleMesh, box: AABB) -> void:
	_faces.append(faces)
	_rocks.append(rock)
	_boxes.append(box.grow(0.1))


## The first rock from one place to another: [where, whether one comes out of it there], or [].
func hit(from: Vector3, to: Vector3) -> Array:
	var nearest: float = INF
	var found: Array = []
	for n: int in _rocks.size():
		if not _boxes[n].intersects_segment(from, to) and not _boxes[n].has_point(from):
			continue
		var there: Dictionary = _rocks[n].intersect_segment(from, to)
		if there.is_empty() or from.distance_squared_to(there["position"]) >= nearest:
			continue
		nearest = from.distance_squared_to(there["position"])
		var k: int = int(there["face_index"]) * 3
		# Godot's fronts wind clockwise: this points into the rock.
		var inward: Vector3 = (_faces[n][k + 1] - _faces[n][k]).cross(_faces[n][k + 2] - _faces[n][k])
		found = [there["position"], inward.dot(to - from) < 0.0, inward]
	return found


func in_rock(at: Vector3) -> bool:
	var votes: int = 0
	for way: Vector3 in [Vector3(0.03, 1, 0.05), Vector3(0.06, -1, 0.02), Vector3(1, 0.05, 0.03), Vector3(-1, 0.02, 0.07), Vector3(0.04, 0.03, 1)]:
		var there: Array = hit(at, at + way * FAR)
		if not there.is_empty():
			votes += 1 if there[1] else -1
	return votes > 0


## How thick the rock is under a crystal's foot, up to FAR.
func thick_under(at: Vector3, normal: Vector3) -> float:
	var there: Array = hit(at - normal * 0.05, at - normal * FAR)
	return FAR if there.is_empty() else at.distance_to(there[0])


## Those of the cluster's crystals that stand in the air with their feet in the rock, the longest always.
func left(crystals: Array[Dictionary], place: Transform3D) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	for crystal: Dictionary in crystals:
		var rooted: bool = _root(crystal, place)
		if found.is_empty() or (rooted and stands_free(crystal, place)):
			found.append(crystal)
	return found


func stands_free(crystal: Dictionary, place: Transform3D) -> bool:
	var stands: Transform3D = place * (crystal["place"] as Transform3D)
	var within: int = 0
	for share: float in LOOKED_AT:
		within += int(in_rock(stands * (Vector3.UP * float(crystal["long"]) * share)))
	for k: int in 3:
		within += int(in_rock(stands * CaveCrystal._corner(crystal, k * 2, true)))
	return within <= 1


## Lengthens its foot until all of its end is in the rock; false if none of them does it.
func _root(crystal: Dictionary, place: Transform3D) -> bool:
	var stands: Transform3D = place * (crystal["place"] as Transform3D)
	var foot: float = crystal["foot"]
	for more: float in DEEPER:
		crystal["foot"] = foot * more
		if range(6).all(func(k: int) -> bool: return in_rock(stands * CaveCrystal._corner(crystal, k, false))):
			return true
	crystal["foot"] = foot
	return false


## What is wrong with where this crystal grows; `crystals` are those left() let be. `others`: where the
## cave's clusters before it stand, each [the place, its size].
func warnings(rock: CaveRock, crystal: CaveCrystal, crystals: Array[Dictionary], place: Transform3D, others: Array[Array]) -> PackedStringArray:
	var found: PackedStringArray = []
	var at: Vector3 = place.origin
	if not stands_free(crystals[0], place):
		found.append("stands mostly in the rock")
	var thick: float = thick_under(at, place.basis.y)
	if thick < THIN + crystal.size * THIN_BY_SIZE:
		found.append("grows on rock only %.1f m thick" % thick)
	var bridge: String = bridge_at(rock, at)
	if bridge != "":
		found.append("grows on a bridge, %s" % bridge)
	if blocks(crystals, place):
		found.append("blocks the way past it")
	for other: Array in others:
		var away: float = at.distance_to(other[0])
		if away < NEAR and maxf(crystal.size, other[1]) > minf(crystal.size, other[1]) * UNLIKE:
			found.append("is %.1f m from one of another size (%.1f m, this one %.1f m)" % [away, other[1], crystal.size])
	return found


## The name of the bridge a place in the cave's space is on, or "". A bridge that stands upright is a pillar;
## one that runs through rock has no air under it there and is none.
func bridge_at(rock: CaveRock, at: Vector3) -> String:
	for node: Node in rock.find_children("*", "CavePassage", true, false):
		var passage := node as CavePassage
		if passage.bridge == CavePassage.Bridge.OFF or passage.curve == null:
			continue
		var stands: Transform3D = rock._to_cave(passage)
		var there: Vector3 = stands.affine_inverse() * at
		var on: float = passage.curve.get_closest_offset(there)
		var line: Vector3 = passage.curve.sample_baked(on)
		var along: Vector3 = passage.curve.sample_baked(on + 0.5) - passage.curve.sample_baked(on - 0.5)
		if absf(along.normalized().y) > PILLAR_STEEP:
			continue
		var off: Vector3 = there - line
		if Vector2(off.x, off.z).length() < passage.size_at(on).x * 0.5 + BY_A_BRIDGE and off.y < 1.0 and off.y > -passage.bridge_thickness - 1.5 \
				and thick_under(stands * (line + Vector3.DOWN * 0.5), Vector3.UP) < passage.bridge_thickness + 2.0:
			return passage.name
	return ""


## Whether the large crystals among these cut a piece of floor off that one gets to without them.
func blocks(crystals: Array[Dictionary], place: Transform3D) -> bool:
	var solid: Array[Array] = []  # [from, to, how thick]
	var lowest: float = INF
	var largest: float = 0.0
	for crystal: Dictionary in crystals:
		if crystal["long"] >= CaveCrystal.SOLID_FROM:
			var stands: Transform3D = place * (crystal["place"] as Transform3D)
			solid.append([stands.origin, stands * CaveCrystal._point(crystal), float(crystal["thick"]) * 0.9])
			lowest = minf(lowest, minf(stands.origin.y, (stands * CaveCrystal._point(crystal)).y))
			largest = maxf(largest, crystal["long"])
	if solid.is_empty():
		return false
	var floors: Dictionary[Vector2i, float] = _floor_round(place, largest, lowest)
	var open: Dictionary[Vector2i, bool] = {}
	for square: Vector2i in floors:
		var at := Vector3(place.origin.x + square.x * GRID, floors[square], place.origin.z + square.y * GRID)
		if not solid.any(func(one: Array) -> bool:
				var near: PackedVector3Array = Geometry3D.get_closest_points_between_segments(at + Vector3.UP * 0.3, at + Vector3.UP * HEIGHT, one[0], one[1])
				return near[0].distance_to(near[1]) < BODY + float(one[2])):
			open[square] = true
	var pieces: int = 0
	while not open.is_empty():
		var reached: Array[Vector2i] = [open.keys()[0]]
		open.erase(reached[0])
		var k: int = 0
		while k < reached.size():
			for way: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
				var next: Vector2i = reached[k] + way
				if open.has(next) and absf(floors[next] - floors[reached[k]]) <= STEP:
					open.erase(next)
					reached.append(next)
			k += 1
		pieces += int(reached.size() >= CUT_OFF)
	return pieces > 1


## The floor one walks to round a cluster as if it were not there: squares of the grid from the place's
## middle, each with its height. Empty if there is none within a body's height under its lowest.
func _floor_round(place: Transform3D, largest: float, lowest: float) -> Dictionary[Vector2i, float]:
	var found: Dictionary[Vector2i, float] = {}
	var squares: int = ceili((ROUND + largest) / GRID)
	var middle: Vector3 = place.origin
	var out: Vector3 = middle + place.basis.y * 0.8
	var queue: Array[Vector2i] = []
	for n: int in 60:  # outward in a spiral, for the first square that is floor
		var square := Vector2i((Vector2(out.x - middle.x, out.z - middle.z) / GRID + Vector2.from_angle(n * 2.4) * sqrt(n) * 1.2).round())
		var over := Vector3(middle.x + square.x * GRID, out.y, middle.z + square.y * GRID)
		if in_rock(over) or not hit(out, over).is_empty():
			continue
		var ground: Array = hit(over, over + Vector3.DOWN * FAR)
		if ground.is_empty() or ground[0].y < lowest - HEIGHT:
			continue
		var high: float = _walked(middle, square, ground[0].y)
		if not is_nan(high):
			found[square] = high
			queue.append(square)
			break
	var k: int = 0
	while k < queue.size():
		for way: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var next: Vector2i = queue[k] + way
			if found.has(next) or Vector2(next).length() > squares:
				continue
			var high: float = _walked(middle, next, found[queue[k]])
			if is_nan(high):
				continue
			var a := Vector3(middle.x + queue[k].x * GRID, found[queue[k]] + 0.9, middle.z + queue[k].y * GRID)
			if hit(a, Vector3(middle.x + next.x * GRID, high + 0.9, middle.z + next.y * GRID)).is_empty():
				found[next] = high
				queue.append(next)
		k += 1
	return found


## The floor's height on a square, coming from beside it at this height; NAN if one cannot stand there.
func _walked(middle: Vector3, square: Vector2i, from: float) -> float:
	var over := Vector3(middle.x + square.x * GRID, from + 0.9, middle.z + square.y * GRID)
	var ground: Array = hit(over, over + Vector3.DOWN * (0.9 + STEP))
	if ground.is_empty() or ground[1] or absf((ground[2] as Vector3).normalized().y) < STEEP:
		return NAN
	var high: float = (ground[0] as Vector3).y
	if high > from + STEP or not hit(Vector3(over.x, high + 0.2, over.z), Vector3(over.x, high + HEIGHT, over.z)).is_empty():
		return NAN
	for way: Vector3 in [Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK]:
		var chest := Vector3(over.x, high + 1.0, over.z)
		if not hit(chest, chest + way * BODY).is_empty():
			return NAN
	return high
