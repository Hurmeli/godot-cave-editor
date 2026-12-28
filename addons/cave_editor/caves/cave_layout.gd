class_name CaveLayout
extends RefCounted
## The shapes of a generated cave, or of one piece of it, before they become nodes: its
## chambers (Room), its passages (Passage) and the places another piece can join it (Port).
## Cave types (CaveWarren, CaveFissure) make pieces; CaveSystem places them, joins their
## ports with tunnels and builds the CaveRock scene.
##
## The rules every generated cave keeps live here: walked floors no steeper than MAX_SLOPE,
## WALL_MARGIN of rock between shapes that do not join, ROOF of rock overhead, and passages
## at least MIN_FLOOR_WIDTH wide and MIN_CLEAR high.

## Steepest a walked floor may get (rise over run, about 23 degrees).
const MAX_SLOPE: float = 0.42
## Rock between chambers' bounding circles, in metres.
const GAP: float = 6.0
## Rock a passage keeps from shapes it does not join: the 2 m minimum plus the noise.
const WALL_MARGIN: float = 3.0
## Rock over every roof, beyond the noise.
const ROOF: float = 2.5
## Two passages leave a chamber at least this far apart, in radians.
const MIN_FORK: float = deg_to_rad(35.0)
const TUNNEL_FLOOR_BELOW: float = 1.2
const CRAWL_FLOOR_BELOW: float = 0.9
## Narrowest a walked floor gets, and lowest a passage's roof, in metres: the player is
## 1.8 m tall and got stuck in the first trial caves' tightest spots.
const MIN_FLOOR_WIDTH: float = 1.8
const MIN_CLEAR: float = 2.4
## Bezier handles are this fraction of the span between a point's neighbours.
const HANDLE: float = 0.2
## Passages that share a port may come closer than WALL_MARGIN this near it (a fork).
const PORT_REACH: float = 6.0
## Blend of a link that runs level along a piece's floor where it joins (Port.beyond).
const LEVEL_JOIN_BLEND: float = 0.4
const SHAFT_CHANCE: float = 0.6
const COLUMN_CHANCE: float = 0.45
## The hill over the mouth (centre as in trial 1), and the entrance tunnel's way into it,
## hill-relative: from the grass outside down to where it turns for the first chamber.
const HILL_CENTER := Vector3(0, -1, 0)
const ENTRANCE: Array[Vector3] = [Vector3(0, 1.1, 20), Vector3(0, 0.8, 12), Vector3(-2, -0.5, 4), Vector3(-4, -3, -3)]


## A chamber, or the mouth (the end of the entrance's fixed part: a point, not a chamber).
class Room:
	var number: int  ## within its piece, from 1
	var piece: int = 0
	var base: Vector3  ## the middle of the floor
	var size: Vector3
	var yaw: float
	var lobe_offset := Vector3.ZERO  ## horizontal, from base; ZERO for no lobe
	var lobe_size := Vector3.ZERO
	var lobe_yaw: float
	## More air carved with it (a breakdown's lobes, alcoves, domes and hollows): each
	## {"name", "offset" (from base; its y is the shape's floor), "size", "yaw", "floor"
	## (false: no flat floor, the whole ellipsoid, centred at offset)}, and maybe "block"
	## (a rounded box, with "corner" and maybe "outline"), "roughness", "blend" (else the
	## chamber's) and "crisp". Those
	## with a floor near the chamber's count in floor_edge; radius holds them all.
	var bays: Array[Dictionary] = []
	var radius: float  ## horizontal radius that holds it all
	var inner: float  ## a radius that is surely air at floor level
	var clear: float  ## floor to roof in the middle
	var roughness: float
	var links: Array[Vector3] = []  ## horizontal directions passages leave in
	var column := Vector3.ZERO  ## horizontal direction of a rock column; ZERO for none
	var column_width: float
	var shaft: bool = false
	var shaft_at := Vector3.ZERO  ## the floor under the shaft
	var sky: bool = false  ## open to the sky (a breakdown's fallen-in dome): daylight inside
	var is_mouth: bool = false
	## "" for a warren's chamber; "hall" or "shelf" for a great hall's (no column or shaft).
	var kind: String = ""
	## The scene node's name; "" for Chamber<number>.
	var label: String = ""
	## A viewpoint for looking at it (eye, target); ZERO eye for none (look across it).
	var view_eye := Vector3.ZERO
	var view_target := Vector3.ZERO

	## How far from the middle, going this way (horizontal, normalised), the floor reaches.
	## A passage must be at the floor's height by then, or it ends in a ledge over it.
	## With bays off, the main ellipsoid's floor only (a spot sure to be on its floor).
	func floor_edge(direction: Vector3, with_bays: bool = true) -> float:
		if is_mouth:
			return 0.0
		var edge: float = Room._ray_exit(Vector3.ZERO, size, yaw, direction)
		if lobe_offset != Vector3.ZERO:
			edge = maxf(edge, Room._ray_exit(lobe_offset, lobe_size, lobe_yaw, direction))
		# A bay's floor at the chamber's level carries it on: a passage must be down to it
		# by its far side, or it ends in a ledge over it.
		for bay: Dictionary in bays if with_bays else []:
			if bay["floor"] and absf((bay["offset"] as Vector3).y) < 0.5:
				edge = maxf(edge, Room._ray_exit(CaveLayout.flat(bay["offset"] as Vector3), bay["size"],
						bay["yaw"], direction))
		return edge + roughness + 0.5

	## Where a passage starts inside the chamber: a little in from floor_edge, so they
	## overlap, but not to the middle. Where a passage's floor lies on the chamber's, the
	## smooth union of the two lowers it by up to a quarter of the blend, a groove.
	func rim_inside(direction: Vector3) -> float:
		if is_mouth:
			return 0.0
		return maxf(floor_edge(direction) - 2.5, inner * 0.3)

	## Where a ray from the middle leaves an ellipsoid's section at floor height. The floor
	## is cut a quarter of its height under its centre, where the section is sqrt(3)/2 of
	## its horizontal radii (share; other heights have other shares). 0 if the ray misses it.
	static func _ray_exit(center: Vector3, ellipsoid: Vector3, angle: float, direction: Vector3,
			share: float = 0.866) -> float:
		var to_local: Basis = Basis(Vector3.UP, angle).inverse()
		var axes := Vector2(ellipsoid.x, ellipsoid.z) * 0.5 * share
		if axes.x <= 0.0 or axes.y <= 0.0:
			return 0.0
		var from3: Vector3 = to_local * -center
		var way3: Vector3 = to_local * direction
		var from := Vector2(from3.x, from3.z) / axes
		var way := Vector2(way3.x, way3.z) / axes
		var a: float = way.dot(way)
		var b: float = 2.0 * from.dot(way)
		var c: float = from.dot(from) - 1.0
		var discriminant: float = b * b - 4.0 * a * c
		if discriminant < 0.0:
			return 0.0
		return maxf((-b + sqrt(discriminant)) / (2.0 * a), 0.0)

	func top() -> float:
		var highest: float = base.y + clear + roughness
		for bay: Dictionary in bays:
			var size: Vector3 = bay["size"]
			var offset: Vector3 = bay["offset"]
			var roof: float = offset.y + (size.y * 0.75 if bay["floor"] else size.y * 0.5)
			highest = maxf(highest, base.y + roof + roughness)
		return highest

	## Turned by yaw about the origin, then moved by offset.
	func move(yaw_by: float, offset: Vector3) -> void:
		var turn := Basis(Vector3.UP, yaw_by)
		base = turn * base + offset
		yaw += yaw_by
		lobe_offset = turn * lobe_offset
		lobe_yaw += yaw_by
		for bay: Dictionary in bays:
			bay["offset"] = turn * (bay["offset"] as Vector3)
			bay["yaw"] = (bay["yaw"] as float) + yaw_by
		for k: int in links.size():
			links[k] = turn * links[k]
		column = turn * column
		shaft_at = turn * shaft_at + offset
		if view_eye != Vector3.ZERO:
			view_eye = turn * view_eye + offset
			view_target = turn * view_target + offset


## A place another piece can join this one: a chamber (any way out), or a point in a
## passage's air with the way a joining tunnel must leave in (a fissure's end, a ledge).
class Port:
	var name: String
	var piece: int = 0
	var at: Vector3  ## on the floor
	var out := Vector3.ZERO  ## horizontal; ZERO: any way (a chamber)
	var room: Room  ## the chamber, or null
	## How far back into the piece's air a joining tunnel starts (non-chamber ports).
	var inset: float = 2.0
	var used: bool = false
	## A ledge on a fissure's wall: a spot the walk must reach, and a way out sideways.
	var ledge: bool = false
	## A crack's cross-section here (half width, height_scale); ZERO: a round tunnel joins.
	var section := Vector2.ZERO
	## A next piece joins here before anywhere else (a lava tube's ends: it is a route
	## between caves, not a dead end).
	var through: bool = false
	## How far the piece's floor reaches out past at, along out (non-chamber ports): a
	## joining tunnel stays level that far. A wide tube's flat floor runs on under its
	## rounded end; a link that sloped down onto it met it in a step the player could
	## drop down but not climb.
	var beyond: float = 0.0

	## What passages joined here share, for the clearance rule: the chamber, or the port.
	func anchor() -> RefCounted:
		return room if room != null else self

	func direction_to(target: Vector3) -> Vector3:
		return out if out != Vector3.ZERO else CaveLayout.flat(target - at).normalized()

	## Where a joining tunnel leaves the piece's floor, going this way.
	func exit_point(direction: Vector3) -> Vector3:
		if room != null:
			return at + direction * room.floor_edge(direction)
		return at + direction * beyond

	## Where a joining tunnel starts, inside the piece's air.
	func inside_point(direction: Vector3) -> Vector3:
		if room != null:
			return at + direction * room.rim_inside(direction)
		return at - direction * inset

	func move(yaw_by: float, offset: Vector3) -> void:
		var turn := Basis(Vector3.UP, yaw_by)
		at = turn * at + offset
		out = turn * out


## Rock put back in a chamber (a boulder, part of a pillar, a fallen block): a CaveChamber
## with fill on, built after every carve of its piece.
class Fill:
	var name: String
	var piece: int = 0
	var center: Vector3
	var size: Vector3
	var yaw: float
	## Leaning after the yaw: about its own x (pitch) and z (roll), radians.
	var tilt := Vector2.ZERO
	## A box with rounded edges (CaveChamber.block), not an ellipsoid.
	var block: bool = false
	var corner: float = 0.5
	var roughness: float = 0.6
	var blend: float = 1.2
	## Meshed with sharp edges (CaveChamber.crisp).
	var crisp: bool = false
	## A block's outline from above (CaveChamber.outline); empty for a box.
	var outline := PackedVector2Array()
	## Built only in these styles (CaveRock.Style); empty for all. A feature that needs
	## another build in sharp rock has one set of fills for each.
	var styles: Array[int] = []
	## A sloping top (CaveChamber.top_slope, top_drop), in the block's own x and z.
	var top_slope := Vector2.ZERO
	var top_drop: float = 0.0

	func move(yaw_by: float, offset: Vector3) -> void:
		center = Basis(Vector3.UP, yaw_by) * center + offset
		yaw += yaw_by


## A tunnel, crawlspace, dead end, shaft, fissure, ledge or ramp.
class Passage:
	var name: String
	var kind: String  ## entrance, tunnel, loop, crawl, dead_end, shaft, link, fissure, ledge
	var piece: int = 0  ## -1: joins pieces (links) or belongs to the whole cave (the shaft)
	var points := PackedVector3Array()  ## the curve's points
	var radius: float = 2.0
	var end_radius: float = 0.0
	var height_scale: float = 1.0
	var floor_below: float = TUNNEL_FLOOR_BELOW
	var flat_floor: bool = true
	var roughness: float = 0.7
	var blend: float = 1.0
	## Rooms and ports it joins: near one it shares with another passage, the two may
	## come closer than WALL_MARGIN.
	var anchors: Array = []
	var samples := PackedVector3Array()  ## every metre along the curve
	var sample_radii := PackedFloat32Array()
	## Spheres that hold the passage (a stack of them where it is taller than wide), for
	## the clearance checks.
	var blobs := PackedVector3Array()
	var blob_radii := PackedFloat32Array()
	var box: AABB

	func make_curve() -> Curve3D:
		var curve := Curve3D.new()
		var n: int = points.size()
		for i: int in n:
			var handle: Vector3 = Vector3.ZERO
			if i > 0 and i < n - 1:
				handle = (points[i + 1] - points[i - 1]) * HANDLE
			curve.add_point(points[i], -handle, handle)
		return curve

	func measure() -> void:
		var curve: Curve3D = make_curve()
		var length: float = curve.get_baked_length()
		var count: int = maxi(1, ceili(length))
		samples = PackedVector3Array()
		sample_radii = PackedFloat32Array()
		blobs = PackedVector3Array()
		blob_radii = PackedFloat32Array()
		var far: float = end_radius if end_radius > 0.0 else radius
		for k: int in count + 1:
			var t: float = float(k) / count
			var at: Vector3 = curve.sample_baked(t * length, true)
			var r: float = lerpf(radius, far, t)
			samples.append(at)
			sample_radii.append(r)
			var reach: float = r * (height_scale - 1.0)
			var h: float = -reach
			while true:
				blobs.append(at + Vector3.UP * h)
				blob_radii.append(r)
				if h >= reach:
					break
				h = minf(h + r, reach)
		box = AABB(blobs[0], Vector3.ZERO)
		for p: Vector3 in blobs:
			box = box.expand(p)
		box = box.grow(maxf(radius, far) + WALL_MARGIN)

	## Highest point the rock's surface may reach, noise included.
	func top() -> float:
		var highest: float = -INF
		for k: int in samples.size():
			highest = maxf(highest, samples[k].y + (sample_radii[k] + roughness) * height_scale)
		return highest

	func lowest_floor() -> float:
		var lowest: float = INF
		for p: Vector3 in samples:
			lowest = minf(lowest, p.y - floor_below)
		return lowest

	func move(yaw_by: float, offset: Vector3) -> void:
		var turn := Basis(Vector3.UP, yaw_by)
		for k: int in points.size():
			points[k] = turn * points[k] + offset
		measure()


var rooms: Array[Room] = []
var passages: Array[Passage] = []
var ports: Array[Port] = []
var fills: Array[Fill] = []
## Loose stones too small for the grid (CaveStones): Vector4(x, y, z, size), a point just
## over the floor they lie on and their longest side.
var stones := PackedVector4Array()
## The entrance's mouth, hill and grass, if this cave (or piece) has the entrance.
var mouth: Room
var hill_size := Vector3.ZERO
var spawn: Vector3
var entrance: Vector3
## Places the walk must reach: [{name, floor}].
var spots: Array[Dictionary] = []
## Viewpoints for looking at a piece: [{name, eye, target, floor}].
var views: Array[Dictionary] = []
## The pieces it was made of: [{type, size}].
var pieces: Array[Dictionary] = []


## Adds the hill and the mouth. Returns the entrance tunnel's way in (curve points), which
## the first tunnel continues from the mouth.
func make_entrance(rng: RandomNumberGenerator) -> PackedVector3Array:
	var mirror: float = -1.0 if rng.randf() < 0.5 else 1.0
	hill_size = Vector3(rng.randf_range(30, 36), 16, rng.randf_range(24, 28))
	var way_in := PackedVector3Array()
	for p: Vector3 in ENTRANCE:
		way_in.append(Vector3(p.x * mirror, p.y, p.z))
	spawn = Vector3(way_in[0].x, 0.05, way_in[0].z + 8.0)
	entrance = Vector3(way_in[0].x, 0.0, way_in[0].z)
	mouth = Room.new()
	mouth.is_mouth = true
	mouth.base = way_in[way_in.size() - 1] + Vector3.DOWN * TUNNEL_FLOOR_BELOW
	return way_in


## A port for a chamber, at its floor's current height. (The chamber does not keep it:
## the two would refer to each other and never be freed.)
static func port_of(room: Room) -> Port:
	var port := Port.new()
	port.room = room
	port.piece = room.piece
	port.name = "%d" % room.number if not room.is_mouth else "Mouth"
	port.at = room.base
	return port


## A passage from port a to port b: out of a's air, wiggling sideways, into b's. With
## lead_in, that is the start (the entrance from the grass) and a is the mouth.
func join(a: Port, b: Port, kind: String, rng: RandomNumberGenerator, lead_in := PackedVector3Array(),
		passage_name: String = "") -> Passage:
	var passage := Passage.new()
	passage.kind = kind
	passage.anchors = [a.anchor(), b.anchor()]
	passage.piece = a.piece if a.piece == b.piece else -1
	if passage_name != "":
		passage.name = passage_name
	elif kind == "entrance":
		passage.name = "Entrance"
	else:
		passage.name = "%s%s_%s" % [{"crawl": "Crawl", "loop": "Loop", "link": "Link"}.get(kind, "Tunnel"), a.name, b.name]
	if kind == "crawl":
		passage.radius = 1.6
		passage.floor_below = CRAWL_FLOOR_BELOW
		passage.roughness = 0.3
		passage.blend = 0.6
	elif a.section != Vector2.ZERO and b.section != Vector2.ZERO:
		# Two cracks' ends: the crack runs on, the narrower and lower of the two.
		passage.radius = minf(a.section.x, b.section.x)
		passage.height_scale = minf(a.section.y, b.section.y)
		passage.floor_below = CaveFissure.FLOOR_SHARE * passage.radius * passage.height_scale
		passage.roughness = CaveFissure.ROUGHNESS
		passage.blend = 1.0
	else:
		passage.radius = 2.2 if kind == "entrance" else rng.randf_range(2.0, 2.4)
		passage.roughness = 0.75 if kind == "entrance" else rng.randf_range(0.55, 0.8)
	if a.beyond > 0.0 or b.beyond > 0.0:
		# It runs level along the piece's floor for a few metres: where two shapes' floors
		# lie in one plane, blending them sinks the floor by about blend / 4 (0.4 m at 1.0,
		# a hollow the walk scenario failed).
		passage.blend = minf(passage.blend, LEVEL_JOIN_BLEND)
	var up: Vector3 = Vector3.UP * passage.floor_below
	var leave: Vector3 = a.direction_to(b.at)
	var arrive: Vector3 = b.direction_to(a.at)  # out of b, towards a
	var points := PackedVector3Array()
	if lead_in.is_empty():
		points.append(a.inside_point(leave) + up)
		points.append(a.exit_point(leave) + up)
	else:
		points.append_array(lead_in)
	var from: Vector3 = points[points.size() - 1]
	var to: Vector3 = b.exit_point(arrive) + up
	var run: float = flat(to - from).length()
	var along: Vector3 = flat(to - from).normalized()
	var side := Vector3(-along.z, 0, along.x)
	var bends: int = clampi(int(run / 9.0), 1, 3)
	var swing: float = clampf(run * 0.18, 1.0, 5.0)
	for k: int in bends:
		var t: float = float(k + 1) / (bends + 1)
		points.append(from.lerp(to, t) + side * rng.randf_range(-1.0, 1.0) * swing)
	points.append(to)
	points.append(b.inside_point(arrive) + up)
	passage.points = points
	passage.measure()
	return passage


## Does a passage keep WALL_MARGIN of rock from every chamber and passage here it does not
## join? Near a chamber or port two passages share, they may come closer: that is a fork.
## Chambers and passages of piece own (if given) are not checked: the passage is part of it.
func clear(passage: Passage, own: int = -2) -> bool:
	for room: Room in rooms:
		if not passage.anchors.has(room) and room.piece != own and _too_near(room, passage, room.top()):
			return false
	for other: Passage in passages:
		if not other.box.intersects(passage.box) or other.piece == own:
			continue
		var shared: Array = []
		for anchor: RefCounted in passage.anchors:
			if other.anchors.has(anchor):
				shared.append(anchor)
		# Only what is in the other's box, which has the margin and its widest, can be too near it.
		var near: AABB = other.box.grow(maxf(passage.radius, passage.end_radius) + 0.01)
		for k: int in passage.blobs.size():
			var p: Vector3 = passage.blobs[k]
			if not near.has_point(p) or _near_any(shared, p):
				continue
			for m: int in other.blobs.size():
				var q: Vector3 = other.blobs[m]
				if p.distance_to(q) - passage.blob_radii[k] - other.blob_radii[m] < WALL_MARGIN \
						and not _near_any(shared, q):
					return false
	return true


## Does a piece, where it is now, keep its rock from everything here?
func fits(piece: CaveLayout) -> bool:
	if not rooms_fit(piece):
		return false
	for room: Room in piece.rooms:
		var top_: float = room.top()
		for passage: Passage in passages:
			if _too_near(room, passage, top_):
				return false
	for passage: Passage in piece.passages:
		if not clear(passage):
			return false
	return true


## Do its chambers keep GAP from the chambers here, once it is moved by `offset`? (Most places a piece is
## tried in fail this, the quickest check.)
func rooms_fit(piece: CaveLayout, offset := Vector3.ZERO) -> bool:
	for room: Room in piece.rooms:
		var middle: Vector2 = flat2(room.base + offset)
		for other: Room in rooms:
			if middle.distance_to(flat2(other.base)) < room.radius + other.radius + GAP:
				return false
	return true


## Is a passage within WALL_MARGIN of a chamber whose highest point is top_ (Room.top())?
static func _too_near(room: Room, passage: Passage, top_: float) -> bool:
	# The passage's box has the margin and its widest: where it does not reach the chamber's cylinder, nothing is.
	var wide: float = room.radius + 0.01
	var cylinder := AABB(Vector3(room.base.x - wide, room.base.y - 0.01, room.base.z - wide),
			Vector3(wide * 2.0, maxf(top_ - room.base.y, 0.0) + 0.02, wide * 2.0))
	if not passage.box.intersects(cylinder):
		return false
	for k: int in passage.blobs.size():
		if _distance(room, passage.blobs[k], top_) - passage.blob_radii[k] < WALL_MARGIN:
			return true
	return false


func _near_any(anchors: Array, p: Vector3) -> bool:
	for anchor: RefCounted in anchors:
		if anchor is Room:
			var room: Room = anchor
			if flat2(p).distance_to(flat2(room.base)) < room.radius + 4.0:
				return true
		elif flat2(p).distance_to(flat2((anchor as Port).at)) < PORT_REACH:
			return true
	return false


## Adds a passage and notes, in each chamber it joins, the way it leaves.
func link(passage: Passage) -> void:
	passages.append(passage)
	for anchor: RefCounted in passage.anchors:
		var room := anchor as Room
		if room == null or room.is_mouth:
			continue
		# From the end nearer the chamber, the first point outside it.
		var from_start: bool = flat2(passage.samples[0]).distance_to(flat2(room.base)) \
				<= flat2(passage.samples[passage.samples.size() - 1]).distance_to(flat2(room.base))
		var count: int = passage.samples.size()
		for n: int in count:
			var p: Vector3 = passage.samples[n if from_start else count - 1 - n]
			if flat2(p).distance_to(flat2(room.base)) > room.inner:
				room.links.append(flat(p - room.base).normalized())
				break


## Adds another piece's shapes (already placed) to this one.
func merge(piece: CaveLayout, type_name: String, size_name: String) -> void:
	rooms.append_array(piece.rooms)
	passages.append_array(piece.passages)
	ports.append_array(piece.ports)
	fills.append_array(piece.fills)
	stones.append_array(piece.stones)
	spots.append_array(piece.spots)
	views.append_array(piece.views)
	if piece.mouth != null:
		mouth = piece.mouth
		hill_size = piece.hill_size
		spawn = piece.spawn
		entrance = piece.entrance
	pieces.append({"type": type_name, "size": size_name})


## Turns everything by yaw about the origin, then moves it by offset.
func move(yaw_by: float, offset: Vector3) -> void:
	var turn := Basis(Vector3.UP, yaw_by)
	for room: Room in rooms:
		room.move(yaw_by, offset)
	for passage: Passage in passages:
		passage.move(yaw_by, offset)
	for port: Port in ports:
		if port.room == null:
			port.move(yaw_by, offset)
		else:
			port.at = port.room.base
	for fill: Fill in fills:
		fill.move(yaw_by, offset)
	for n: int in stones.size():
		var at: Vector3 = turn * Vector3(stones[n].x, stones[n].y, stones[n].z) + offset
		stones[n] = Vector4(at.x, at.y, at.z, stones[n].w)
	for spot: Dictionary in spots:
		spot["floor"] = turn * (spot["floor"] as Vector3) + offset
		if spot.has("via"):
			spot["via"] = turn * (spot["via"] as Vector3) + offset
	for view: Dictionary in views:
		for key: String in ["eye", "target", "floor"]:
			view[key] = turn * (view[key] as Vector3) + offset


## Highest point of any roof, noise included (shafts and skylights, which reach the
## grass, aside).
func top() -> float:
	var highest: float = -INF
	for room: Room in rooms:
		highest = maxf(highest, room.top())
	for passage: Passage in passages:
		if passage.kind != "shaft" and passage.kind != "skylight":
			highest = maxf(highest, passage.top())
	return highest


func lowest_floor() -> float:
	var lowest: float = INF
	for room: Room in rooms:
		lowest = minf(lowest, room.base.y)
	for passage: Passage in passages:
		if passage.flat_floor:
			lowest = minf(lowest, passage.lowest_floor())
	return lowest


## The middle of its footprint.
func center() -> Vector3:
	var box := AABB()
	var first: bool = true
	for room: Room in rooms:
		box = AABB(room.base, Vector3.ZERO) if first else box.expand(room.base)
		first = false
	for passage: Passage in passages:
		for p: Vector3 in passage.samples:
			box = AABB(p, Vector3.ZERO) if first else box.expand(p)
			first = false
	return flat(box.get_center())


## A shaft from a shallow chamber's roof up to the grass, away from the hill.
func add_shaft(rng: RandomNumberGenerator) -> void:
	var order: Array[Room] = rooms.duplicate()
	order.sort_custom(func(x: Room, y: Room) -> bool: return x.base.y > y.base.y)
	for room: Room in order:
		if room.base.y < -14.0:
			return
		if room.kind != "":
			continue
		var hill: Vector2 = Vector2(hill_size.x, hill_size.z) * 0.5
		if hill != Vector2.ZERO and ((flat2(room.base) - Vector2(HILL_CENTER.x, HILL_CENTER.z)) / hill).length() < 1.3:
			continue
		var angle: float = rng.randf_range(0.0, TAU)
		var at: Vector3 = room.base + Vector3(cos(angle), 0, sin(angle)) * room.inner * 0.25
		var passage := Passage.new()
		passage.kind = "shaft"
		passage.name = "Shaft"
		passage.piece = -1
		passage.anchors = [room]
		passage.radius = 1.6
		passage.end_radius = 1.3
		passage.flat_floor = false
		passage.roughness = 0.2
		passage.blend = 0.6
		var bottom: float = room.base.y + room.clear - 1.2
		passage.points = PackedVector3Array([Vector3(at.x, bottom, at.z),
				Vector3(at.x + 0.5, (bottom + 2.5) * 0.5, at.z + 0.5), Vector3(at.x + 0.5, 2.5, at.z)])
		passage.measure()
		if clear(passage):
			room.shaft = true
			room.shaft_at = Vector3(at.x, room.base.y, at.z)
			passages.append(passage)
			return


## Rock columns in big chambers, away from where the passages leave.
func add_columns(rng: RandomNumberGenerator) -> void:
	for room: Room in rooms:
		if room.kind != "" or room.shaft or room.inner < 5.5 or rng.randf() >= COLUMN_CHANCE:
			continue
		var best := Vector3.ZERO
		var best_gap: float = 0.0
		for k: int in 12:
			var angle: float = TAU * k / 12.0
			var direction := Vector3(cos(angle), 0, sin(angle))
			var gap: float = PI
			for link_direction: Vector3 in room.links:
				gap = minf(gap, direction.angle_to(link_direction))
			if gap > best_gap:
				best_gap = gap
				best = direction
		if best_gap >= deg_to_rad(60.0):
			room.column = best
			room.column_width = rng.randf_range(2.0, 2.8)


func has_passage(passage_name: String) -> bool:
	for passage: Passage in passages:
		if passage.name == passage_name:
			return true
	return false


## Distance from a point to a chamber's bounding cylinder (floor up to roof).
static func room_distance(room: Room, p: Vector3) -> float:
	return _distance(room, p, room.top())


static func _distance(room: Room, p: Vector3, top_: float) -> float:
	var across: float = maxf(Vector2(p.x, p.z).distance_to(Vector2(room.base.x, room.base.z)) - room.radius, 0.0)
	var up: float = maxf(maxf(room.base.y - p.y, p.y - top_), 0.0)
	return Vector2(across, up).length()


static func fork_ok(room: Room, direction: Vector3) -> bool:
	if room.is_mouth:
		return true
	for link_direction: Vector3 in room.links:
		if direction.angle_to(link_direction) < MIN_FORK:
			return false
	return true


static func flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z)


static func flat2(v: Vector3) -> Vector2:
	return Vector2(v.x, v.z)


## The cave scene. Each piece's shapes go under a node named after it (group_names), the
## tunnels between pieces under Links, rock columns last (a fill after the carves puts
## rock back). The root's metadata "cave" tells levels and scenarios where things are:
## spawn, entrance, rooms ([{floor, inner, clear, column, shaft, shaft_at}]), deepest
## (index into rooms), spots, views, teleport, pieces, and the generator's numbers (info).
func build(cave_name: String, noise_seed: int, group_names: Array[String], info: Dictionary,
		style: CaveRock.Style = CaveRock.Style.ROUGH) -> CaveRock:
	var rock := CaveRock.new()
	rock.name = cave_name
	rock.noise_seed = noise_seed
	rock.style = style

	if hill_size != Vector3.ZERO:
		var hill := CaveChamber.new()
		hill.name = "Hill"
		hill.position = HILL_CENTER
		hill.size = hill_size
		hill.fill = true
		hill.roughness = 0.7
		hill.blend = 3.0
		_add(rock, rock, hill)

	var groups: Array[Node3D] = []
	for group_name: String in group_names:
		var group := Node3D.new()
		group.name = group_name
		_add(rock, rock, group)
		groups.append(group)
	var links := Node3D.new()
	links.name = "Links"
	var columns := Node3D.new()
	columns.name = "Columns"

	var room_info: Array = []
	var deepest: int = 0
	for room: Room in rooms:
		var into: Node3D = groups[room.piece]
		var label: String = room.label if room.label != "" else "Chamber%d" % room.number
		_add(rock, into, _chamber(label, room.base, room.size, room.yaw, room.roughness))
		if room.lobe_offset != Vector3.ZERO:
			_add(rock, into, _chamber("%sLobe" % label, room.base + room.lobe_offset, room.lobe_size,
					room.lobe_yaw, room.roughness))
		for bay: Dictionary in room.bays:
			var shape: CaveChamber = _chamber("%s%s" % [label, bay["name"]], room.base + (bay["offset"] as Vector3),
					bay["size"], bay["yaw"], room.roughness)
			if not bay["floor"]:
				shape.floor_offset = -(bay["size"] as Vector3).y  # below it: no floor cut
				shape.position = room.base + (bay["offset"] as Vector3)
			if bay.get("block", false):
				shape.block = true
				shape.corner = bay["corner"]
				shape.outline = bay.get("outline", PackedVector2Array())
			shape.roughness = bay.get("roughness", shape.roughness)
			shape.blend = bay.get("blend", shape.blend)
			shape.crisp = bay.get("crisp", false)
			_add(rock, into, shape)
		var entry: Dictionary = {"floor": room.base, "inner": room.inner, "clear": room.clear,
				"column": room.column, "shaft": room.shaft, "shaft_at": room.shaft_at, "sky": room.sky}
		if room.view_eye != Vector3.ZERO:
			entry.merge({"eye": room.view_eye, "target": room.view_target})
		room_info.append(entry)
		if room.base.y < (room_info[deepest]["floor"] as Vector3).y:
			deepest = room_info.size() - 1

	var shafts: Array[CaveTunnel] = []
	for passage: Passage in passages:
		var tunnel := CaveTunnel.new()
		tunnel.name = passage.name
		tunnel.curve = passage.make_curve()
		tunnel.radius = passage.radius
		tunnel.end_radius = passage.end_radius
		tunnel.height_scale = passage.height_scale
		tunnel.flat_floor = passage.flat_floor
		tunnel.floor_below = passage.floor_below
		tunnel.roughness = passage.roughness
		tunnel.blend = passage.blend
		if passage.kind == "shaft":
			shafts.append(tunnel)
		elif passage.piece < 0:
			if links.get_parent() == null:
				_add(rock, rock, links)
			_add(rock, links, tunnel)
		else:
			_add(rock, groups[passage.piece], tunnel)
	# Rock put back, after its piece's carves (links only reach a chamber's rim, where
	# there are none).
	for fill: Fill in fills:
		if not fill.styles.is_empty() and not fill.styles.has(style):
			continue
		var shape := CaveChamber.new()
		shape.name = fill.name
		shape.position = fill.center
		shape.rotation = Vector3(fill.tilt.x, fill.yaw, fill.tilt.y)
		shape.size = fill.size
		shape.fill = true
		shape.block = fill.block
		shape.corner = fill.corner
		shape.roughness = fill.roughness
		shape.blend = fill.blend
		shape.crisp = fill.crisp
		shape.outline = fill.outline
		shape.top_slope = fill.top_slope
		shape.top_drop = fill.top_drop
		_add(rock, groups[fill.piece], shape)
	for tunnel: CaveTunnel in shafts:
		_add(rock, rock, tunnel)
	if not stones.is_empty():
		var loose := CaveStones.new()
		loose.name = "Stones"
		loose.stones = stones
		loose.look_seed = noise_seed
		_add(rock, rock, loose)

	for room: Room in rooms:
		if room.column == Vector3.ZERO:
			continue
		if columns.get_parent() == null:
			_add(rock, rock, columns)
		var column := CaveChamber.new()
		column.name = "Column%d_%d" % [room.piece + 1, room.number]
		column.position = room.base + room.column * room.inner * 0.5 + Vector3.UP * room.clear * 0.5
		column.size = Vector3(room.column_width, room.clear + 3.0, room.column_width)
		column.fill = true
		column.roughness = 0.4
		column.blend = 1.2
		_add(rock, columns, column)

	for group: Node3D in [links, columns]:
		if group.get_parent() == null:
			group.free()

	var teleport: Vector3 = (room_info[deepest]["floor"] as Vector3) if not room_info.is_empty() else spawn
	if not views.is_empty():
		teleport = views[0]["floor"]
	var meta: Dictionary = info.duplicate()
	meta.merge({
		"spawn": spawn, "entrance": entrance, "rooms": room_info, "deepest": deepest,
		"spots": spots.duplicate(true), "views": views.duplicate(true), "pieces": pieces.duplicate(true),
		"teleport": teleport,
	})
	rock.set_meta(&"cave", meta)
	return rock


static func _chamber(chamber_name: String, base: Vector3, size: Vector3, yaw: float, roughness: float) -> CaveChamber:
	var chamber := CaveChamber.new()
	chamber.name = chamber_name
	chamber.size = size
	chamber.floor_offset = -size.y * 0.25
	chamber.position = base + Vector3.UP * size.y * 0.25
	chamber.rotation.y = yaw
	chamber.roughness = roughness
	chamber.blend = 1.5
	return chamber


static func _add(rock: CaveRock, parent: Node, node: Node) -> void:
	parent.add_child(node)
	node.owner = rock
