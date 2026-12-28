class_name CaveClimbLinks
extends RefCounted
## Climb links for goblins: where the navmesh stops at
## the top of a rock face with walkable floor at its foot, a NavigationLink3D joins the two,
## both ways, on navigation layer CLIMB_LAYER. Only goblins' path queries include that
## layer (GoblinBrain), so their routes go up and down walls; other creatures' do not.
##
## Found at bake time from the navmesh and the rock (CaveField): along each open edge of
## the navmesh (an edge only one polygon has), every SPACING metres, a probe goes out from
## the edge; where the floor in front drops by MIN_HEIGHT to MAX_HEIGHT, the face below is
## followed down. It is a climb if the face is there all the way down (overhanging at most
## MAX_OVERHANG, leaning out at most as far as it is high), there is room in front of it
## for the body, headroom over the lip, and navmesh at the foot. Links are kept at least
## LINK_SPACING apart.
##
## Each link carries metadata "climb": {lip (the face's top edge at floor height, on the
## link's top side), foot (the face's foot, under the lip), out (horizontal, from the face
## into the air in front of it)}, in the link's parent's space.

## Navigation layer 2 (bit value 2): goblins' climbs.
const CLIMB_LAYER: int = 2
## Faces lower than this are stepped or jumped; higher than MAX_HEIGHT are not climbed.
const MIN_HEIGHT: float = 1.0
const MAX_HEIGHT: float = 40.0
const SPACING: float = 1.0
const LINK_SPACING: float = 3.0
## How far out from the navmesh's edge the lip is looked for (the navmesh stops about its
## agent radius short of it).
const LIP_REACH: float = 2.5
const PROBE_STEP: float = 0.25
## The lip is the last probe whose floor is within this of the top's (metres).
const LIP_DROP: float = 0.3
## Past the lip the floor is followed out this far while it drops by more than
## FLAT_ENOUGH a probe (a rounded lip), to the floor at the foot.
const FOOT_SEARCH: float = 4.0
const FLAT_ENOUGH: float = 0.1
## The face, followed down: sampled every FACE_STEP metres of height; the body needs
## ROOM metres of air in front of it.
const FACE_STEP: float = 0.5
const ROOM: float = 0.5
## The face may lie this far behind the lip below it (an overhang), and may not jump in
## or out more than FACE_JUMP between two samples.
const MAX_OVERHANG: float = 1.0
const FACE_JUMP: float = 1.0
const HEADROOM: float = 1.2
## The navmesh at the foot must be within this of it (flat) and this near its height.
const FOOT_REACH: float = 1.75
const FOOT_HEIGHT: float = 0.6
## A climb costs this many times its length to a path (a goblin climbs about a third as
## fast as it jogs), and this much to start.
const TRAVEL_COST: float = 3.0
const ENTER_COST: float = 4.0


## The climbs of a navmesh over a rock: [{bottom, top, lip, foot, out}], all in the
## navmesh's space (the field's cave space).
static func find(navmesh: NavigationMesh, field: CaveField, triangles: _Triangles = null) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	var vertices: PackedVector3Array = navmesh.get_vertices()
	if vertices.is_empty():
		return found
	# Open edges: those only one polygon has, with that polygon's middle.
	var owners: Dictionary[Vector2i, int] = {}
	var middles: Array[Vector3] = []
	for p: int in navmesh.get_polygon_count():
		var polygon: PackedInt32Array = navmesh.get_polygon(p)
		var middle := Vector3.ZERO
		for v: int in polygon:
			middle += vertices[v]
		middles.append(middle / polygon.size())
		for n: int in polygon.size():
			var a: int = polygon[n]
			var b: int = polygon[(n + 1) % polygon.size()]
			var key := Vector2i(mini(a, b), maxi(a, b))
			owners[key] = -1 if owners.has(key) else p
	# The navmesh's triangles in BUCKET metre squares, for the closest point at a face's
	# foot (a navigation map would do it, but it is built in the background).
	if triangles == null:
		triangles = _Triangles.new()
		triangles.add(navmesh)
	for key: Vector2i in owners:
		var polygon: int = owners[key]
		if polygon < 0:
			continue
		var a: Vector3 = vertices[key.x]
		var b: Vector3 = vertices[key.y]
		var along := Vector3(b.x - a.x, 0.0, b.z - a.z)
		var length: float = along.length()
		if length < 0.01:
			continue
		var out := Vector3(along.z, 0.0, -along.x) / length
		if out.dot(a - middles[polygon]) < 0.0:
			out = -out
		var count: int = maxi(1, int(length / SPACING))
		for s: int in count:
			var at: Vector3 = a.lerp(b, (s + 0.5) / count)
			var climb: Dictionary = _climb_at(at, out, field, triangles)
			if climb.is_empty():
				continue
			var near: bool = false
			for other: Dictionary in found:
				if (other["top"] as Vector3).distance_to(climb["top"]) < LINK_SPACING \
						or (other["bottom"] as Vector3).distance_to(climb["bottom"]) < LINK_SPACING:
					near = true
					break
			if not near:
				found.append(climb)
	return found


## A climb from the navmesh's edge at `at` going `out`, or {}.
static func _climb_at(at: Vector3, out: Vector3, field: CaveField, triangles: _Triangles) -> Dictionary:
	var top_floor: float = field.floor_under(at + Vector3.UP * 0.5, 1.5)
	if is_nan(top_floor):
		return {}
	# Out to the drop: the first probe whose floor is far below. The lip is the last one
	# before it still level with the top: a rounded edge between is too steep to stand on.
	var lip_at: float = -1.0
	var level_at: float = 0.0
	var bottom_floor: float = NAN
	var d: float = PROBE_STEP
	while d <= LIP_REACH:
		var probe: Vector3 = Vector3(at.x, top_floor + 0.5, at.z) + out * d
		if field.value_at(probe) >= 0.0:
			return {}  # rock rising in front: a wall, not a drop
		var below: float = field.floor_under(probe, MAX_HEIGHT + 1.0)
		if is_nan(below) or top_floor - below > MIN_HEIGHT:
			lip_at = level_at
			bottom_floor = below
			break
		if top_floor - below < LIP_DROP:
			level_at = d
		d += PROBE_STEP
	if lip_at < 0.0 or is_nan(bottom_floor):
		return {}
	# A rounded lip first drops a little: on out while the floor goes on dropping, to the
	# floor at the foot.
	d += PROBE_STEP
	while d <= lip_at + FOOT_SEARCH:
		var probe: Vector3 = Vector3(at.x, top_floor + 0.5, at.z) + out * d
		if field.value_at(probe) >= 0.0:
			break
		var below: float = field.floor_under(probe, MAX_HEIGHT + 1.0)
		if is_nan(below) or below > bottom_floor - FLAT_ENOUGH:
			break
		bottom_floor = below
		d += PROBE_STEP
	if top_floor - bottom_floor > MAX_HEIGHT:
		return {}
	var lip: Vector3 = Vector3(at.x, top_floor, at.z) + out * lip_at
	for up: float in [0.3, HEADROOM]:
		if field.value_at(lip + Vector3.UP * up) >= 0.0 or field.value_at(lip - out * 0.3 + Vector3.UP * up) >= 0.0:
			return {}
	# Down the face: at each height, how far out from the lip the rock ends.
	var face: float = 0.0
	var h: float = top_floor - FACE_STEP
	while h > bottom_floor + 0.2:
		var found: float = NAN
		var x: float = -MAX_OVERHANG
		var reach: float = lip_at + (top_floor - h) + 0.5  # leaning out at most 45 degrees
		while x <= reach:
			if field.value_at(Vector3(lip.x, h, lip.z) + out * x) < 0.0:
				if x == -MAX_OVERHANG:
					return {}  # air that far back under the lip: overhanging too much
				found = x
				break
			x += PROBE_STEP * 0.5
		if is_nan(found) or absf(found - face) > FACE_JUMP:
			return {}
		if field.value_at(Vector3(lip.x, h, lip.z) + out * (found + ROOM)) >= 0.0:
			return {}
		face = found
		h -= FACE_STEP
	var foot: Vector3 = Vector3(lip.x, bottom_floor, lip.z) + out * face
	var bottom: Vector3 = triangles.closest(foot + out * 0.5 + Vector3.UP * 0.3)
	var flat := Vector2(bottom.x - foot.x, bottom.z - foot.z)
	if flat.length() > FOOT_REACH or absf(bottom.y - bottom_floor) > FOOT_HEIGHT \
			or Vector2(out.x, out.z).dot(flat) < -0.2:
		return {}
	var top: Vector3 = triangles.closest(at)
	return {"bottom": bottom, "top": top, "lip": lip, "foot": foot, "out": out}


## Adds the climbs as NavigationLink3D children of parent (whose space they are in).
static func add_links(parent: Node, climbs: Array[Dictionary]) -> void:
	var n: int = 0
	for climb: Dictionary in climbs:
		n += 1
		var link := NavigationLink3D.new()
		link.name = "Climb%d" % n
		link.bidirectional = true
		link.navigation_layers = CLIMB_LAYER
		link.start_position = climb["bottom"]
		link.end_position = climb["top"]
		link.travel_cost = TRAVEL_COST
		link.enter_cost = ENTER_COST
		link.set_meta(&"climb", {"lip": climb["lip"], "foot": climb["foot"], "out": climb["out"]})
		parent.add_child(link)


## A link's climb ({lip, foot, out, bottom, top} in global space), or {} if it is not one.
static func climb_of(link: Object) -> Dictionary:
	var node := link as NavigationLink3D
	if node == null or not node.has_meta(&"climb"):
		return {}
	var meta: Dictionary = node.get_meta(&"climb")
	var to_world: Transform3D = node.global_transform
	return {
		"lip": to_world * (meta["lip"] as Vector3),
		"foot": to_world * (meta["foot"] as Vector3),
		"out": (to_world.basis * (meta["out"] as Vector3)).normalized(),
		"bottom": to_world * node.start_position,
		"top": to_world * node.end_position,
	}


## A navmesh's polygons as triangles, bucketed by BUCKET metre squares, for closest().
class _Triangles:
	const BUCKET: float = 4.0
	var corners := PackedVector3Array()  # three per triangle
	var buckets: Dictionary[Vector2i, PackedInt32Array] = {}

	func add(navmesh: NavigationMesh) -> void:
		var vertices: PackedVector3Array = navmesh.get_vertices()
		for p: int in navmesh.get_polygon_count():
			var polygon: PackedInt32Array = navmesh.get_polygon(p)
			for n: int in range(1, polygon.size() - 1):
				var t: int = corners.size() / 3
				var tri: Array[Vector3] = [vertices[polygon[0]], vertices[polygon[n]], vertices[polygon[n + 1]]]
				corners.append_array(tri)
				var low := Vector2(minf(minf(tri[0].x, tri[1].x), tri[2].x), minf(minf(tri[0].z, tri[1].z), tri[2].z))
				var high := Vector2(maxf(maxf(tri[0].x, tri[1].x), tri[2].x), maxf(maxf(tri[0].z, tri[1].z), tri[2].z))
				for i: int in range(floori(low.x / BUCKET), floori(high.x / BUCKET) + 1):
					for j: int in range(floori(low.y / BUCKET), floori(high.y / BUCKET) + 1):
						var key := Vector2i(i, j)
						if not buckets.has(key):
							buckets[key] = PackedInt32Array()
						buckets[key].append(t)

	## The closest point on the navmesh within a bucket or so of p (INF if none).
	func closest(p: Vector3) -> Vector3:
		var best: Vector3 = Vector3.INF
		var best_distance: float = INF
		var home := Vector2i(floori(p.x / BUCKET), floori(p.z / BUCKET))
		for i: int in range(-1, 2):
			for j: int in range(-1, 2):
				for t: int in buckets.get(home + Vector2i(i, j), PackedInt32Array()):
					var q: Vector3 = _on_triangle(p, corners[t * 3], corners[t * 3 + 1], corners[t * 3 + 2])
					var distance: float = q.distance_squared_to(p)
					if distance < best_distance:
						best_distance = distance
						best = q
		return best

	## The point of triangle abc nearest p (Ericson, Real-Time Collision Detection 5.1.5).
	static func _on_triangle(p: Vector3, a: Vector3, b: Vector3, c: Vector3) -> Vector3:
		var ab: Vector3 = b - a
		var ac: Vector3 = c - a
		var ap: Vector3 = p - a
		var d1: float = ab.dot(ap)
		var d2: float = ac.dot(ap)
		if d1 <= 0.0 and d2 <= 0.0:
			return a
		var bp: Vector3 = p - b
		var d3: float = ab.dot(bp)
		var d4: float = ac.dot(bp)
		if d3 >= 0.0 and d4 <= d3:
			return b
		var vc: float = d1 * d4 - d3 * d2
		if vc <= 0.0 and d1 >= 0.0 and d3 <= 0.0:
			return a + ab * (d1 / (d1 - d3))
		var cp: Vector3 = p - c
		var d5: float = ab.dot(cp)
		var d6: float = ac.dot(cp)
		if d6 >= 0.0 and d5 <= d6:
			return c
		var vb: float = d5 * d2 - d1 * d6
		if vb <= 0.0 and d2 >= 0.0 and d6 <= 0.0:
			return a + ac * (d2 / (d2 - d6))
		var va: float = d3 * d6 - d5 * d4
		if va <= 0.0 and (d4 - d3) >= 0.0 and (d5 - d6) >= 0.0:
			return b + (c - b) * ((d4 - d3) / ((d4 - d3) + (d5 - d6)))
		var denominator: float = 1.0 / (va + vb + vc)
		return a + ab * (vb * denominator) + ac * (vc * denominator)
