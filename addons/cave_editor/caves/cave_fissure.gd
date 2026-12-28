class_name CaveFissure
extends RefCounted
## Cave type "fissure": a tall, narrow crack along a
## fault line. Mostly straight, with small kinks and the odd sideways jog, a floor that
## barely slopes, and ledges partway up the walls.
##
## The crack is one CaveTunnel whose cross-section is an upright ellipse (height_scale),
## cut by a flat floor low in it, so the floor is narrower than the middle and the walls
## close in overhead. A ledge is a short ordinary tunnel beside it at a height, whose
## floor makes a shelf along the wall. Large fissures fork once.
##
## Ports: both ends and the end of the fork (a joining tunnel continues along the crack),
## and each ledge (a joining tunnel leaves sideways at the ledge's height, which is how a
## ledge is reached: from another piece, looking down into the crack).

const SIZES: Dictionary = {
	"small": {"length": Vector2(30, 40), "ledges": 1, "fork": false},
	"medium": {"length": Vector2(50, 65), "ledges": 2, "fork": false},
	"large": {"length": Vector2(75, 95), "ledges": 2, "fork": true},
}
## Half the crack's width at its widest, and its floor-to-top height, in metres.
const HALF_WIDTH := Vector2(1.5, 1.8)
const HEIGHT := Vector2(10.0, 18.0)
## The floor is cut this fraction of the half height under the middle: the floor is then
## 0.94 of the widest width (at 0.35), at least 2.8 m (2.7 m in a fork). Narrower floors
## (2.2 m at 0.6) broke the navmesh: creatures keep 0.75 m from walls, and the rough walls
## eat into the floor's edges.
const FLOOR_SHARE: float = 0.35
const ROUGHNESS: float = 0.35
const SEGMENT := Vector2(8.0, 13.0)
const KINK: float = deg_to_rad(12.0)
const JOG_CHANCE: float = 0.3
const JOG := Vector2(1.5, 2.5)
## Rise over run of the floor, at most (well under CaveLayout.MAX_SLOPE).
const FLOOR_SLOPE: float = 0.12
const LEDGE_HEIGHT := Vector2(3.5, 5.5)
const LEDGE_LENGTH := Vector2(8.0, 12.0)
## A tunnel-sized tube: its floor is 3.6 m wide. Crawlspace size (1.6, 0.9: 2.6 m) is too
## narrow for creatures, and broke the navmesh where a ramp's toe turned into the crack.
const LEDGE_RADIUS: float = 2.1
const LEDGE_FLOOR_BELOW: float = 1.1
## How far out from the crack's middle line a ledge's middle line runs, beyond its half
## width: the shelf's floor reaches about 3.2 m into the wall. At 0.6 (with a smaller
## tube) half of it hung over the crack and the rest was too narrow for the navmesh
## (creatures keep 0.75 m from edges).
const LEDGE_OUT: float = 1.4
## Rise over run of a ledge's ramp down to the crack floor, measured along the crack's
## middle. Well under CaveLayout.MAX_SLOPE: on the outside of a bend the ramp's own way is
## shorter, and its curve steepens where it leaves the level shelf (0.3 gave 0.52).
const RAMP_SLOPE: float = 0.25
## How smoothly a ledge's air joins the crack's. Where its ramp nears the floor, the lip
## between them is low enough for the navmesh to cross but, at 0.8, still too steep for
## the player (no jumping, 45 degree slopes at most): it got stuck there.
const LEDGE_BLEND: float = 1.6
## How far out from the crack's middle, beyond its half width, a ledge's ramp runs: the
## rib of rock between them is then over 2 m (the wall rule) with both rough.
const RAMP_OUT: float = 5.0
## Floor points along the crack the ramp's toe takes to turn back into it. At 5 the turn
## was so sharp its floor narrowed past what the navmesh needs.
const TOE: int = 8
## A ledge lower than this (no room for a longer ramp) is not made.
const MIN_RISE: float = 3.0
## Places along the crack a ledge tries before it is left out.
const LEDGE_PLACES: int = 10
const FORK_ANGLE := Vector2(deg_to_rad(35.0), deg_to_rad(55.0))
const FORK_LENGTH := Vector2(18.0, 26.0)


## A fissure piece running from the origin towards -z, its floor starting at y = 0
## (CaveSystem moves it into place).
static func make(rng: RandomNumberGenerator, size_name: String, piece: int) -> CaveLayout:
	var spec: Dictionary = SIZES[size_name]
	var layout := CaveLayout.new()
	var half: float = rng.randf_range(HALF_WIDTH.x, HALF_WIDTH.y)
	var height: float = rng.randf_range(HEIGHT.x, HEIGHT.y)
	var stretch: float = height / ((1.0 + FLOOR_SHARE) * half)
	var floor_below: float = FLOOR_SHARE * half * stretch

	var line: PackedVector3Array = _fault_line(rng, Vector3.ZERO, Vector3.FORWARD, rng.randf_range(
			(spec["length"] as Vector2).x, (spec["length"] as Vector2).y))
	var main: CaveLayout.Passage = _crack("Fissure", line, half, stretch, floor_below, piece)
	var ends: Array[CaveLayout.Port] = [
		_end_port("End1", line[0], line[0] - line[1], half, stretch, piece),
		_end_port("End2", line[line.size() - 1], line[line.size() - 1] - line[line.size() - 2], half, stretch, piece),
	]
	layout.ports.append_array(ends)
	layout.passages.append(main)

	var taken: Dictionary = {-1.0: [], 1.0: []}  # stretches of each wall a ledge or fork has
	if spec["fork"]:
		var at: int = int(main.samples.size() * rng.randf_range(0.45, 0.6))
		var along: Vector3 = CaveLayout.flat(main.samples[at + 1] - main.samples[at - 1]).normalized()
		var turn: float = rng.randf_range(FORK_ANGLE.x, FORK_ANGLE.y) * (-1.0 if rng.randf() < 0.5 else 1.0)
		var start: Vector3 = main.samples[at] + Vector3.DOWN * floor_below
		var branch_line: PackedVector3Array = _fault_line(rng, start, along.rotated(Vector3.UP, turn),
				rng.randf_range(FORK_LENGTH.x, FORK_LENGTH.y))
		var branch_half: float = half * 0.95
		layout.passages.append(_crack("Fork", branch_line, branch_half, stretch, FLOOR_SHARE * branch_half * stretch, piece))
		# Turning left (+) leaves through the -side wall (_side: along x up).
		(taken[-1.0 if turn > 0.0 else 1.0] as Array).append(Vector2i(at - 4, at + 14))  # it heads on forwards, out through a shelf's zone
		var tip: int = branch_line.size() - 1
		layout.ports.append(_end_port("End3", branch_line[tip], branch_line[tip] - branch_line[tip - 1], branch_half, stretch, piece))

	var floor_line: PackedVector3Array = PackedVector3Array()  # the crack's floor, a point a metre
	var walked := PackedFloat32Array()  # and how far along it each is
	for k: int in main.samples.size():
		floor_line.append(main.samples[k] + Vector3.DOWN * floor_below)
		walked.append(0.0 if k == 0 else walked[k - 1] + CaveLayout.flat(main.samples[k] - main.samples[k - 1]).length())
	var ledges: int = spec["ledges"]
	var made: int = 0
	for n: int in ledges:
		var rise: float = minf(rng.randf_range(LEDGE_HEIGHT.x, LEDGE_HEIGHT.y),
				height - CaveLayout.MIN_CLEAR - LEDGE_FLOOR_BELOW)
		var reach: float = rng.randf_range(LEDGE_LENGTH.x, LEDGE_LENGTH.y) * 0.5
		var first_side: float = -1.0 if rng.randf() < 0.5 else 1.0
		var found: Dictionary = {}
		var side_sign: float = first_side
		var at: int = 0
		# Somewhere in this ledge's share of the crack (then anywhere), a wall and a way down where the
		# whole ledge, ramp and toe, keeps clear of the other ledges and the fork:
		# crossing one opens a hole in its floor. The longer way down first.
		for place: int in LEDGE_PLACES:
			var share: float = (n + rng.randf()) / ledges if place < LEDGE_PLACES / 2 else rng.randf()
			var t: float = lerpf(0.08, 0.92, share)
			at = clampi(int(main.samples.size() * t), 2, main.samples.size() - 3)
			var longer: int = 1 if walked[walked.size() - 1] - walked[at] > walked[at] else -1
			for option: Vector2i in [Vector2i(1, longer), Vector2i(-1, longer), Vector2i(1, -longer), Vector2i(-1, -longer)]:
				side_sign = first_side * option.x
				var tried: Dictionary = _ledge(floor_line, walked, at, side_sign, option.y, rise, reach, half, piece)
				if tried.is_empty():
					continue
				var span: Vector2i = tried["span"]
				var clear: bool = true
				for other: Vector2i in taken[side_sign]:
					clear = clear and (span.y + 8 < other.x or other.y + 8 < span.x)  # 2 m of rock between
				if clear:
					found = tried
					(taken[side_sign] as Array).append(span)
					break
			if not found.is_empty():
				break
		if found.is_empty():
			continue
		made += 1
		var ledge: CaveLayout.Passage = found["passage"]
		ledge.name = "Ledge%d" % made
		layout.passages.append(ledge)
		var port := CaveLayout.Port.new()
		port.name = "Ledge%d" % made
		port.piece = piece
		port.at = floor_line[at] + _side(floor_line, at, side_sign) * (half + LEDGE_OUT)
		port.at.y = found["shelf"]
		port.out = _side(floor_line, at, side_sign)
		port.ledge = true  # inset 2 m: at 1 m a link's curve kinked too steeply leaving it
		layout.ports.append(port)

	# Everything here is one space: near any of its ports, its passages may meet.
	var all_ports: Array = []  # untyped: anchors hold chambers too
	all_ports.append_array(layout.ports)
	for passage: CaveLayout.Passage in layout.passages:
		passage.anchors = all_ports.duplicate()
	for port: CaveLayout.Port in layout.ports:
		layout.spots.append({"name": "fissure %d %s" % [piece + 1, port.name.to_lower()], "floor": port.at})
	var into: Vector3 = (line[1] - line[0]).normalized()
	var stand: Vector3 = line[0] + CaveLayout.flat(into) * 4.0
	layout.views.append({"name": "fissure%d" % (piece + 1), "eye": stand + Vector3.UP * 1.7,
			"target": line[1] + Vector3.UP * 4.0, "floor": stand})
	return layout


## A ledge: a shelf rise metres up the crack's wall beside floor point at, reach metres
## either way, whose far end turns into the rock as a side passage that runs down to the
## crack's floor at a walkable slope and opens back into it: every ledge can be climbed
## from the crack. The ramp goes the way way says, follows the crack's wall (straight, it
## would come too close where the crack bends), and if the crack ends first the shelf is
## lower.
## Returns {passage, shelf (its floor's height), span (the floor points it runs beside)},
## or {} if way (+1 on along the crack, -1 back) has too little room to climb MIN_RISE.
static func _ledge(floor_line: PackedVector3Array, walked: PackedFloat32Array, at: int, side_sign: float,
		way: int, rise: float, reach: float, half: float, piece: int) -> Dictionary:
	var last: int = floor_line.size() - 1
	var shelf: float = floor_line[at].y + rise
	# The shelf's far end, its near end, then down the wall until the slope allows.
	var far: int = _index_at(walked, walked[at] - way * reach)
	var near: int = _index_at(walked, walked[at] + way * reach)
	# Run measured along the ramp's own way, out in the rock: inside a bend it is shorter
	# than the crack's.
	var foot: int = near
	var run: float = 0.0
	var room: int = TOE + 3  # keep the foot this many points from the crack's end
	while true:
		var next: int = foot + way
		if next < room or next > last - room:
			break
		run += CaveLayout.flat(_beside(floor_line, next, side_sign, half + RAMP_OUT)
				- _beside(floor_line, foot, side_sign, half + RAMP_OUT)).length()
		foot = next
		if shelf - floor_line[foot].y <= RAMP_SLOPE * run:
			break
	shelf = minf(shelf, floor_line[foot].y + RAMP_SLOPE * run)
	if shelf - floor_line[at].y < MIN_RISE or (far - at) * way > 0 or (near - at) * way < 0:
		return {}
	var up: Vector3 = Vector3.UP * LEDGE_FLOOR_BELOW
	var points := PackedVector3Array()
	var step: int = 3 * way
	var k: int = far
	while (k - near) * way < 0:
		var p: Vector3 = floor_line[k] + _side(floor_line, k, side_sign) * (half + LEDGE_OUT)
		points.append(Vector3(p.x, shelf, p.z) + up)
		k += step
	# The ramp turns into the wall, behind a rib of rock, and runs down there to the
	# crack's floor; then a level toe turns back into the crack. (Down beside the crack, the
	# lip between the two was low enough near the bottom for the navmesh to cross but too
	# steep for the player, who got stuck there.)
	k = near
	var done: float = 0.0
	while (k - foot) * way < 0:
		var share: float = done / maxf(run, 0.01)
		var out: float = lerpf(half + LEDGE_OUT, half + RAMP_OUT, smoothstep(0.0, 0.3, share))
		var p: Vector3 = floor_line[k] + _side(floor_line, k, side_sign) * out
		# Not right by the foot: two close points kink the curve, and its floor dips.
		if absf(walked[foot] - walked[k]) > 2.0:
			points.append(Vector3(p.x, lerpf(shelf, floor_line[foot].y, share), p.z) + up)
		for j: int in 3:
			if (k + way - foot) * way > 0:
				break
			done += CaveLayout.flat(_beside(floor_line, k + way, side_sign, half + RAMP_OUT)
					- _beside(floor_line, k, side_sign, half + RAMP_OUT)).length()
			k += way
	points.append(floor_line[foot] + _side(floor_line, foot, side_sign) * (half + RAMP_OUT) + up)
	var toe: int = foot + TOE * way
	points.append(floor_line[toe] + _side(floor_line, toe, side_sign) * half * 0.3 + up)
	var ledge := CaveLayout.Passage.new()
	ledge.kind = "ledge"
	ledge.piece = piece
	ledge.radius = LEDGE_RADIUS
	ledge.floor_below = LEDGE_FLOOR_BELOW
	ledge.roughness = 0.4
	ledge.blend = LEDGE_BLEND
	ledge.points = points
	ledge.measure()
	return {"passage": ledge, "shelf": shelf, "span": Vector2i(mini(far, toe), maxi(far, toe))}


## The floor point nearest distance metres along the line.
static func _index_at(walked: PackedFloat32Array, distance: float) -> int:
	var best: int = 0
	for k: int in walked.size():
		if absf(walked[k] - distance) < absf(walked[best] - distance):
			best = k
	return best


## The point out metres across the crack from floor point k, to the side_sign side.
static func _beside(floor_line: PackedVector3Array, k: int, side_sign: float, out: float) -> Vector3:
	return floor_line[k] + _side(floor_line, k, side_sign) * out


## Across the crack at floor point k, to the side_sign side.
static func _side(floor_line: PackedVector3Array, k: int, side_sign: float) -> Vector3:
	var a: Vector3 = floor_line[maxi(k - 2, 0)]
	var b: Vector3 = floor_line[mini(k + 2, floor_line.size() - 1)]
	return CaveLayout.flat(b - a).normalized().cross(Vector3.UP).normalized() * side_sign


## Floor points from start, heading roughly along direction for length metres, with
## kinks, jogs and a gently wandering height.
static func _fault_line(rng: RandomNumberGenerator, start: Vector3, direction: Vector3, length: float) -> PackedVector3Array:
	var line := PackedVector3Array([start])
	var heading: Vector3 = CaveLayout.flat(direction).normalized()
	var travelled: float = 0.0
	while travelled < length:
		var step: float = rng.randf_range(SEGMENT.x, SEGMENT.y)
		heading = heading.rotated(Vector3.UP, rng.randf_range(-KINK, KINK))
		var last: Vector3 = line[line.size() - 1]
		var next: Vector3 = last + heading * step
		next.y = last.y + rng.randf_range(-FLOOR_SLOPE, FLOOR_SLOPE) * step
		# Level at both ends: a link holds its floor level a few metres into the crack (its
		# port's inset), and on a sloping end the two floors met in a step.
		if travelled == 0.0 or travelled + step >= length:
			next.y = last.y
		if travelled > 0.0 and rng.randf() < JOG_CHANCE:
			# The crack steps sideways: this segment runs a little across.
			var side: Vector3 = heading.cross(Vector3.UP).normalized() * (-1.0 if rng.randf() < 0.5 else 1.0)
			next += side * rng.randf_range(JOG.x, JOG.y)
		line.append(next)
		travelled += step
	return line


static func _crack(crack_name: String, line: PackedVector3Array, half: float, stretch: float, floor_below: float,
		piece: int) -> CaveLayout.Passage:
	var crack := CaveLayout.Passage.new()
	crack.kind = "fissure"
	crack.name = crack_name
	crack.piece = piece
	crack.radius = half
	crack.height_scale = stretch
	crack.floor_below = floor_below
	crack.roughness = ROUGHNESS
	crack.blend = 1.0
	var points := PackedVector3Array()
	for p: Vector3 in line:
		points.append(p + Vector3.UP * floor_below)
	crack.points = points
	crack.measure()
	return crack


## An end of the crack. Its cross-section goes with it, so a link to another fissure's end
## carries the crack on (CaveLayout.join).
static func _end_port(port_name: String, at: Vector3, outward: Vector3, half: float, stretch: float,
		piece: int) -> CaveLayout.Port:
	var port := CaveLayout.Port.new()
	port.name = port_name
	port.piece = piece
	port.at = at
	port.out = CaveLayout.flat(outward).normalized()
	port.inset = 2.0 + half
	port.section = Vector2(half, stretch)
	return port
