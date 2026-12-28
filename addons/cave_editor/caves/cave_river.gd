@tool
class_name CaveRiver
extends CaveWater
## A river in a cave: it runs down a CavePassage, its bed,
## `depth` deep or as high over that as `levels` says, and the bake fills it as far as the rock lets it: out into
## the rooms it crosses too, where what is off its course stands still. How fast it runs follows
## from how steep it is, or from how much it `carries`, as outside (CaveRiverCourse). CaveSketch.river lays both out.
##
## Where that passage ends in a shaft going down, out of a room's roof say, the river runs over the
## shaft's edge and falls free (WaterFall), down to the last of `levels`: how high the water stands
## that it falls into, a CaveWater's or another river's, which it churns there (CaveWater._churn).
##
## Without `levels` how high it stands follows from its bed's floor, whatever is done to that afterwards: `depth` deep
## over the highest that is still before it, so that it stands deeper where the floor dips, and it falls free into the
## CaveWater nearest under its shaft. It runs from the higher of the passage's ends to the lower. Where an end is in a
## room with still water of its kind, it begins or ends as high as that stands; the bake lets each of the two go on
## where the other ends (join).

## The passage it runs in.
@export var bed: NodePath:
	set(value):
		bed = value
		update_configuration_warnings()
## How deep it runs (metres), where `levels` says nothing.
@export_range(0.1, 10.0, 0.05, "or_greater", "suffix:m") var depth: float = 0.8
## How high the water stands at each of that passage's curve points (metres, in the passage's space).
## Never higher than further up. Empty: it follows from the passage's floor and `depth`.
@export var levels: PackedFloat32Array = []:
	set(value):
		levels = value
		notify_property_list_changed()
		update_configuration_warnings()
## How much water comes down it (cubic metres a second). 0: it runs as fast as it is steep, faster where it is deeper.
## More: so much everywhere, so that it runs fast where it is narrow or shallow, whatever the slope.
@export_range(0.0, 50.0, 0.1, "or_greater", "suffix:m³/s") var carries: float = 0.0

## Its line is taken from the passage at places this far apart (metres), its cells are this wide.
const STATION: float = 1.0
const GRID: float = 0.5
## It falls, and does not run, where it goes down more than this for a metre along; and beside a
## fall's lip, this far before it (metres), what is off its course is at the height of its foot.
const STEEP: float = 0.6
const LIP: float = 4.0
## Rock no more than this far over a fall's own line is run over, this deep (metres).
const OVER: float = 1.5
const FILM: float = 0.15
## How much of the open water's waves runs on it.
const SHELTERED: float = 0.3
## Falling free it is gone from its bed where that lies this much deeper than the river is, no
## further before the edge than the second (metres). Its surface bends down over the edge, by no more
## than the third, and is drawn until SHELTERED metres past it (WaterPool.opens less than 0): from
## there on the WaterFall is.
const EDGE: float = 1.0
const EDGE_WITHIN: float = 4.0
const BENDS: float = 2.5
## From still water at an end of it to its own depth (metres along).
const EVENS: float = 5.0
## Where it runs into that over a shore it is at least so deep (metres).
const THIN: float = 0.2
## An end this far short of a room is in it (metres).
const SHORT: float = 1.5
## Still water and a river are one surface where they stand no further apart than this (metres). The river is drawn
## until the still water is LAPS deep; that ends where the river it feeds has sunk UNDER it.
const JOINS: float = 0.06
const UNDER: float = 0.03
const LAPS: float = 0.12
## So far into still water a river's current and its white go on (metres).
const RUNS_ON: float = 5.0


func _init() -> void:
	reach = 12.0


func _validate_property(property: Dictionary) -> void:
	super(property)
	if property["name"] == "depth" and not levels.is_empty():
		property["usage"] &= ~PROPERTY_USAGE_EDITOR


func _get_configuration_warnings() -> PackedStringArray:
	var passage := get_node_or_null(bed) as CavePassage
	if passage == null:
		return ["Its Bed is no passage: choose the CavePassage it runs down."]
	if not levels.is_empty() and passage.curve != null and levels.size() != passage.curve.point_count:
		return ["Its Levels are %d, %s has %d points. Clear them, and they follow from the passage's floor." % [levels.size(), passage.name, passage.curve.point_count]]
	return []


## How it runs as the shapes are now, without a bake (CaveWaterView.band).
func band() -> Dictionary:
	var course: CaveRiverCourse = _river()
	return CaveWaterView.band(course, CaveMap.to_rock(self, _cave()).origin, landing()) if course != null else {}


func poured_by() -> PackedVector3Array:
	var course: CaveRiverCourse = _river()
	var found := PackedVector3Array()
	for k: int in range(0, course.points.size(), 4) if course != null else []:
		found.append(Vector3(course.points[k].x, course.levels[k], course.points[k].y))
	return found


func box_at(_place: Transform3D) -> AABB:
	var river: CaveRiverCourse = _river()
	if river == null:
		return AABB()
	var low: float = Array(river.levels).min() - WaterPool.DEEPEST * 0.5
	return AABB(Vector3(river.box.position.x, low, river.box.position.y), Vector3(river.box.size.x, river.levels[0] + 1.0 - low, river.box.size.y))


func filled(_place: Transform3D, faces: PackedVector3Array) -> CaveLiquid:
	var river: CaveRiverCourse = _river()
	if river == null:
		push_warning("[cave bake] %s: no passage at %s, or not a height of the water for each of its points" % [name, bed])
		return null
	var course := Rect2(river.points[0], Vector2.ZERO)
	for point: Vector2 in river.points:
		course = course.expand(point)
	course = course.grow(reach + GRID * (WaterPool.INTO_SHORE + 2))
	course = Rect2((course.position / GRID).floor() * GRID, (course.size / GRID).ceil() * GRID)
	var lowest: float = Array(river.levels).min()
	var pool: WaterPool = river._empty(course, GRID, lowest)
	var air: Dictionary[int, PackedVector2Array] = pool.met_by(faces, river.levels[0] + OVER)
	var beside: PackedFloat32Array = _beside(river.levels)
	var heights := PackedFloat32Array()
	heights.resize(pool.depths.size())
	heights.fill(-INF)
	var places := PackedVector2Array()
	places.resize(heights.size())
	var over: Dictionary[int, float] = {}  # the cells past the edge it falls from, and how high it still is there
	var beyond: Dictionary[int, float] = {}  # and how far past
	var edge: int = _edge(river, pool, air) if river.falls_off else -1
	var leaves: float = WaterFall.leaves_at(river.speeds[-1])
	for k: int in heights.size():
		var c: Vector2 = pool.middle(k % pool.across, floori(float(k) / pool.across))
		var at: Vector2 = river.place_at(c.x, c.y)
		places[k] = at
		if at.x < 0.0 or at.y > reach + GRID * 3.0:
			continue
		var on: bool = at.y < river.along(river.halves, at.x)
		heights[k] = river.along(river.levels if on else beside, at.x)
		var by_edge: bool = river.falls_off and at.x > edge - EDGE_WITHIN / CaveRiverCourse.STEP
		if on and not by_edge and _falls(river.levels, roundi(at.x)):
			for stretch: Vector2 in air.get(k, PackedVector2Array()):
				if stretch.x > heights[k] - FILM and stretch.x < heights[k] + OVER:
					heights[k] = stretch.x + FILM
		if at.y > reach:
			air.erase(k)  # as far as it goes
		if by_edge:
			var past: float = (c - river.points[edge]).dot(river.ways[-1])
			if past > GRID * 0.5 or _drops(air.get(k, PackedVector2Array()), heights[k], river.deeps[edge]):
				over[k] = minf(heights[k], river.levels[edge]) - minf(4.9 * pow(maxf(past, 0.0) / leaves, 2.0), BENDS)
				beyond[k] = maxf(past, 0.0)
				heights[k] = -INF
	var seeds := PackedInt32Array()
	for point: Vector2 in river.points:
		var c: Vector2i = pool.cell_at(point.x, point.y)
		var k: int = c.y * pool.across + c.x
		for stretch: Vector2 in air.get(k, PackedVector2Array()):
			if stretch.x < heights[k] and stretch.y > heights[k]:
				seeds.append(k)
				break
	if seeds.size() < river.points.size() * 0.9 - (EDGE_WITHIN / CaveRiverCourse.STEP if river.falls_off else 0.0):
		push_warning("[cave bake] %s: rock in its course, or no bed under it, along %.0f m" % [name, (river.points.size() - seeds.size()) * CaveRiverCourse.STEP])
	pool.fill(seeds, heights, air, Callable())
	for k: int in heights.size():
		if heights[k] == -INF:
			continue
		pool.rises[k] = heights[k] - lowest
		if pool.depths[k] > 0.0:
			river._run(pool, k, pool.middle(k % pool.across, floori(float(k) / pool.across)), places[k])
	for k: int in over:
		pool.rises[k] = over[k] - lowest
		if places[k].y < river.halves[-1] + GRID:
			pool.flows[k] = river.ways[-1] * leaves
			pool.whites[k] = 1.0
	pool.opens.fill(SHELTERED)
	for k: int in beyond:
		pool.opens[k] = SHELTERED - beyond[k]
	if lava:
		river.lay_courses(pool)
	var water: CaveLiquid = _made(pool.trimmed(), 1)
	if river.falls_off:
		var fall := WaterFall.new()
		fall.name = "Fall"
		var from := Vector3(river.points[edge].x, river.levels[edge], river.points[edge].y)
		var to: Vector3 = landing()
		fall.position = from - water.position
		fall.to = to - from
		fall.way = Vector3(river.ways[-1].x, 0.0, river.ways[-1].y)
		fall.leaves = leaves
		fall.wide = river.halves[edge] * 2.0
		fall.deep = river.deeps[edge]
		fall.carries = river.carried
		fall.lava = lava
		water.add_child(fall)
		print("[cave bake] %s falls %.0f m, into the water at (%.1f, %.1f, %.1f)" % [name, from.y - to.y, to.x, to.y, to.z])
	return water


## Where it lands if it falls free at its end (see the top), in the cave's space; INF if it does not.
func landing() -> Vector3:
	var line: Bed = _bed()
	if line == null or not line.falls_out:
		return Vector3.INF
	var at: Vector3 = line.point(line.stops.size() - 1)
	return CaveMap.to_rock(line.passage, _cave()) * Vector3(at.x, _going_down(line)[-1], at.z)


## Cubic metres a second: `carries`, or what its slope brings.
func brings() -> float:
	var course: CaveRiverCourse = _river() if carries <= 0.0 else null
	return course.carried if course != null else carries


## How far it falls there (metres).
func drop() -> float:
	var high: PackedFloat32Array = _going_down(_bed())
	return high[-2] - high[-1]


## The passage it runs in, the way it runs; null if there is none, or `levels` are not one for each of its points.
func _bed() -> Bed:
	var passage := get_node_or_null(bed) as CavePassage
	if passage == null or _cave() == null or passage.curve == null or passage.curve.point_count < 2 \
			or not (levels.is_empty() or levels.size() == passage.curve.point_count):
		return null
	var last: int = passage.curve.point_count - 1
	var up: float = passage.curve.get_point_position(last).y - passage.curve.get_point_position(0).y if levels.is_empty() else levels[-1] - levels[0]
	return Bed.new(passage, up > 0.01)


## Puts this node where the river begins, at the water's height (it is the bake's bed that counts, not this).
func stand_at_its_start() -> void:
	var course: CaveRiverCourse = _river()
	if course != null:
		position = CaveMap.to_rock(get_parent(), _cave()).affine_inverse() * Vector3(course.points[0].x, course.levels[0], course.points[0].y)


## How high the water stands at each of its passage's points (metres, in the passage's space): `levels`, or what follows
## from the passage. Empty if there is none.
func heights() -> PackedFloat32Array:
	var line: Bed = _bed()
	var found: PackedFloat32Array = _going_down(line) if line != null else PackedFloat32Array()
	if line != null and line.back:
		found.reverse()
	return found


## The same in the order it runs past them.
func _going_down(line: Bed) -> PackedFloat32Array:
	if not levels.is_empty():
		var given: PackedFloat32Array = levels.duplicate()
		if line.back:
			given.reverse()
		return given
	var found := PackedFloat32Array()
	var follows: PackedFloat32Array = _follow(line)
	for stop: float in line.stops:
		found.append(follows[clampi(floori(stop / line.runs * (follows.size() - 1)), 0, follows.size() - 1)])
	if line.falls_out:
		found[-1] = _water_under(line)
	return found


## How high it stands at each of a bed's stations, by its floor and the still water at its ends: as high as that as far
## as the bed is in its room, and from there to its own depth within EVENS metres.
func _follow(line: Bed) -> PackedFloat32Array:
	var floors: PackedFloat32Array = line.highest_ahead()
	var from: Still = _still_at(line, floors, false)
	var into: Still = null if line.falls_out else _still_at(line, floors, true)
	var last: int = floors.size() - 1
	var found := PackedFloat32Array()
	for k: int in last + 1:
		if from != null and k <= from.until:
			found.append(from.level)
			continue
		if into != null and k >= into.until:
			found.append(into.level)
			continue
		var deep: float = depth
		if from != null:
			deep = lerpf(from.level - floors[from.until], deep, smoothstep(0.0, EVENS, line.runs * (k - from.until) / last))
		if into != null:
			deep = lerpf(maxf(into.level - floors[into.until], THIN), deep, smoothstep(0.0, EVENS, line.runs * (into.until - k) / last))
		var level: float = floors[k] + deep
		if from != null:
			level = minf(level, from.level)
		if into != null:
			level = maxf(level, into.level)
		found.append(level)
	for k: int in range(last - 1, -1, -1):
		found[k] = maxf(found[k], found[k + 1])
	return found


## Still water at an end of a bed: how high it stands (in the passage's space), and the last of the bed's stations, from
## that end, that is in its room and under it.
class Still:
	var water: CaveWater
	var level: float
	var until: int


## The highest still water of its kind in the room that an end of a bed is in, that stands over the bed there; null: none.
## `floors`: the bed's highest_ahead.
func _still_at(line: Bed, floors: PackedFloat32Array, at_end: bool) -> Still:
	var to_cave: Transform3D = CaveMap.to_rock(line.passage, _cave())
	var last: int = floors.size() - 1
	var first: int = last if at_end else 0
	var way: int = -1 if at_end else 1
	var end: Vector3 = to_cave * line.at(line.runs * first / last)
	var on: Vector3 = end + (end - to_cave * line.at(line.runs * (first + way) / last)).normalized() * SHORT
	var found: Still = null
	for node: Node in _cave().find_children("*", "CaveWater", true, false):
		var water := node as CaveWater
		var at: Vector3 = CaveMap.to_rock(water, _cave()).origin
		if water is CaveRiver or water.lava != lava or (found != null and at.y - to_cave.origin.y <= found.level):
			continue
		for room: Node in CaveMap.shapes_of(_cave(), "CaveRoom"):
			var to_room: Transform3D = CaveMap.to_rock(room, _cave()).affine_inverse()
			var holds: Callable = func(place: Vector3) -> bool: return (room as CaveRoom).holds(to_room * place)
			if (room as CaveRoom).fill or not holds.call(at) or not (holds.call(end) or holds.call(on)):
				continue
			var until: int = first
			if at.y - to_cave.origin.y < floors[first] + UNDER:
				continue
			while until + way >= 0 and until + way <= last and floors[until + way] < at.y - to_cave.origin.y - UNDER and holds.call(to_cave * line.at(line.runs * (until + way) / last)):
				until += way
			found = Still.new()
			found.water = water
			found.level = at.y - to_cave.origin.y
			found.until = until
	return found


## For the bake: what of the air is not for still water, because this river takes it on from there: a Callable (a place
## (x, z), a stretch of air over it: its floor and roof) -> bool; not valid if the river does not come out of that water.
## Without it the water would fill whatever lies lower than it down the river's bed.
func leads_off(water: CaveWater) -> Callable:
	var line: Bed = _bed()
	var course: CaveRiverCourse = _river()
	var from_it: Still = _still_at(line, line.highest_ahead(), false) if course != null else null
	if from_it == null or from_it.water != water:
		return Callable()
	var level: float = CaveMap.to_rock(water, _cave()).origin.y
	var from: int = 0  # as long as it is as high, the still water may go on
	while from < course.levels.size() and course.levels[from] > level - UNDER:
		from += 1
	return func(place: Vector2, stretch: Vector2) -> bool:
		var at: Vector2 = course.place_at(place.x, place.y)
		if at.x < from or at.y > course.along(course.halves, at.x) + STATION:
			return false
		var high: float = course.along(course.levels, at.x)
		return stretch.x < high + OVER and stretch.y > high - course.along(course.deeps, at.x)


## For the bake: where a river runs into still water of its kind, or out of it, the two are one surface: the river ends
## where the still water is as high, and that where the river runs higher over the same bed.
static func join(waters: Array[CaveLiquid]) -> void:
	for river: CaveLiquid in waters:
		for still: CaveLiquid in waters:
			if (river.get_meta(POURED, {}) as Dictionary).get("river", false) and not (still.get_meta(POURED, {}) as Dictionary).get("river", true) \
					and (river is CaveLava) == (still is CaveLava) and river.pool.box().intersects(still.pool.box()):
				_part(river, still)


static func _part(river: CaveLiquid, still: CaveLiquid) -> void:
	var runs: WaterPool = river.pool
	var stands: WaterPool = still.pool
	var ends: Dictionary[int, float] = {}  # the river's cells that end, and how deep the still water is there
	for k: int in runs.depths.size():
		var c: Vector2 = runs.middle(k % runs.across, floori(float(k) / runs.across))
		var there: Vector2i = stands.cell_at(c.x, c.y)
		if runs.open_to_air(k) and absf(runs.level + runs.rises[k] - stands.level) < JOINS and stands.box().has_point(c) \
				and stands.open_to_air(there.y * stands.across + there.x):
			ends[k] = stands.depth_at(c.x, c.y)
	var under := PackedInt32Array()
	for k: int in stands.depths.size():
		var c: Vector2 = stands.middle(k % stands.across, floori(float(k) / stands.across))
		var over: float = runs.level + runs.rise_at(c.x, c.y) - stands.level
		if stands.open_to_air(k) and over >= JOINS and over < runs.depth_at(c.x, c.y):
			under.append(k)
	var mouths := PackedVector2Array()
	var currents := PackedVector2Array()
	var white := PackedFloat32Array()
	for k: int in ends:
		for by: int in [k - 1, k + 1, k - runs.across, k + runs.across]:
			if by >= 0 and by < runs.depths.size() and not ends.has(by) and runs.open_to_air(by) and runs.flows[by] != Vector2.ZERO:
				mouths.append(runs.middle(by % runs.across, floori(float(by) / runs.across)))
				currents.append(runs.flows[by])
				white.append(runs.whites[by])
	stands.run_on(mouths, currents, white, RUNS_ON)
	for k: int in ends:
		CaveSteam._dry(runs, k)
		runs.opens[k] = clampf(LAPS - ends[k], -1.0, runs.opens[k])
	if not under.is_empty():
		stands._let_flow()
	for k: int in under:
		CaveSteam._dry(stands, k)
		stands.opens[k] = -1.0
	for liquid: CaveLiquid in [river, still] if not (ends.is_empty() and under.is_empty()) else []:
		liquid.surface = liquid.pool.surface(1 if liquid == river else STEP)
		(liquid.get_meta(POURED) as Dictionary)["area"] = liquid.pool.area()
		if liquid is CaveLava:
			var over_it: Array = CaveLava.lights_over(liquid.pool)
			(liquid as CaveLava).lights = over_it[0]
			(liquid as CaveLava).areas = over_it[1]
	if not ends.is_empty():
		print("[cave bake] a river joins still water: %.0f m2 of it end there" % (ends.size() * runs.cell * runs.cell))


## How high the CaveWater nearest under a bed's shaft stands (in the passage's space); none: the shaft's own end.
func _water_under(line: Bed) -> float:
	var to_cave: Transform3D = CaveMap.to_rock(line.passage, _cave())
	var end: Vector3 = to_cave * line.at(line.whole)
	var edge: float = (to_cave * line.at(line.runs)).y
	var nearest: float = INF
	var level: float = end.y
	for node: Node in _cave().find_children("*", "CaveWater", true, false):
		var water := node as CaveWater
		var at: Vector3 = CaveMap.to_rock(water, _cave()).origin
		if water is CaveRiver or water.lava != lava or at.y > edge or Vector2(at.x - end.x, at.z - end.z).length() > water.reach:
			continue
		if at.distance_to(end) < nearest:
			nearest = at.distance_to(end)
			level = at.y
	return level - to_cave.origin.y


## A passage as a river runs down it: from its first point to its last, or `back` from its last to its first.
class Bed:
	var passage: CavePassage
	var back: bool
	## How long it is, and how far down it the river runs: to where a shaft going down ends it, if one does.
	var whole: float
	var runs: float
	var falls_out: bool = false
	## How far along its curve points are.
	var stops := PackedFloat32Array()

	func _init(of: CavePassage, back_: bool) -> void:
		passage = of
		back = back_
		var line: Curve3D = passage.curve
		whole = line.get_baked_length()
		runs = whole
		for n: int in line.point_count:
			stops.append(line.get_closest_offset(line.get_point_position(n)) if n < line.point_count - 1 else whole)
		if back:
			stops.reverse()
			for n: int in stops.size():
				stops[n] = whole - stops[n]
		var spans: PackedVector2Array = passage.shaft_spans()
		if not spans.is_empty():
			var last: Vector2 = Vector2(whole - spans[0].y, whole - spans[0].x) if back else spans[-1]
			falls_out = last.y >= whole - 1e-3 and at(last.x).y > at(whole).y
			if falls_out:
				runs = last.x

	## Its floor so far along it, in the passage's space.
	func at(offset: float) -> Vector3:
		return passage.curve.sample_baked(whole - offset if back else offset, true)

	func wide(offset: float) -> float:
		return passage.shape_at(whole - offset if back else offset).x

	func point(n: int) -> Vector3:
		return passage.curve.get_point_position(passage.curve.point_count - 1 - n if back else n)

	## At each of its stations, as far as it runs: the highest its floor is from there on.
	func highest_ahead() -> PackedFloat32Array:
		var found := PackedFloat32Array()
		var count: int = stations()
		for k: int in count + 1:
			found.append(at(runs * k / count).y)
		for k: int in range(count - 1, -1, -1):
			found[k] = maxf(found[k], found[k + 1])
		return found

	func stations() -> int:
		return maxi(ceili(runs / STATION), 2)


## The point of a river falling free from which on there is no bed under its middle: its edge.
static func _edge(river: CaveRiverCourse, pool: WaterPool, air: Dictionary[int, PackedVector2Array]) -> int:
	var last: int = river.points.size() - 1
	var edge: int = last
	for k: int in range(last, maxi(last - roundi(EDGE_WITHIN / CaveRiverCourse.STEP), 0), -1):
		var c: Vector2i = pool.cell_at(river.points[k].x, river.points[k].y)
		if _drops(air.get(c.y * pool.across + c.x, PackedVector2Array()), river.levels[k], river.deeps[k]):
			edge = k
	return edge


## Whether what is under the open air at this height lies far deeper than the river is there.
static func _drops(stretches: PackedVector2Array, height: float, deep: float) -> bool:
	return Array(stretches).any(func(at: Vector2) -> bool: return at.x < height - deep - EDGE and at.y > height)


## Its course in the cave's space, or null.
func _river() -> CaveRiverCourse:
	var line: Bed = _bed()
	if line == null:
		return null
	var to_cave: Transform3D = CaveMap.to_rock(line.passage, _cave())
	var stops: PackedFloat32Array = line.stops
	var stations: Array[Dictionary] = []
	var count: int = line.stations()
	var follows: bool = levels.is_empty()
	var by_bed: PackedFloat32Array = _follow(line) if follows else PackedFloat32Array()
	var high: PackedFloat32Array = _going_down(line)
	var n: int = 0
	var before: float = INF
	for k: int in count + 1:
		var offset: float = line.runs * k / count
		var on: Vector3 = line.at(offset)
		var at: Vector3 = to_cave * on
		var level: float = by_bed[k] if follows else 0.0
		if not follows:
			while n < stops.size() - 2 and offset > stops[n + 1]:
				n += 1
			var t: float = clampf((offset - stops[n]) / maxf(stops[n + 1] - stops[n], 0.01), 0.0, 1.0)
			if high[n] - high[n + 1] > STEEP * (stops[n + 1] - stops[n]) * 0.7:
				t = smoothstep(0.0, 1.0, t)  # as the passage's own line goes down
			level = lerpf(high[n], high[n + 1], t)
			if line.falls_out and n == stops.size() - 2:  # as deep as at the last point before the edge, down over it
				level = high[n] + minf(on.y - line.point(n).y, 0.0)
		before = minf(before, level + at.y - on.y)
		if not stations.is_empty() and (stations[-1]["at"] as Vector2).distance_to(Vector2(at.x, at.z)) < 0.2:
			stations[-1]["level"] = before  # straight down
			continue
		stations.append({"at": Vector2(at.x, at.z), "level": before, "wide": line.wide(offset), "deep": maxf(before - at.y, 0.2)})
	return CaveRiverCourse.new(stations, carries, line.falls_out, false)


## Whether it falls at this point of its line.
static func _falls(heights: PackedFloat32Array, k: int) -> bool:
	return heights[maxi(k - 1, 0)] - heights[mini(k + 1, heights.size() - 1)] > STEEP * 2.0 * CaveRiverCourse.STEP


## How high what is off its course stands beside each point of it: at a fall, as low as its foot.
static func _beside(heights: PackedFloat32Array) -> PackedFloat32Array:
	var low: PackedFloat32Array = heights.duplicate()
	var since: float = INF
	for k: int in range(heights.size() - 2, -1, -1):
		since = 0.0 if _falls(heights, k) else since + CaveRiverCourse.STEP
		if since <= LIP:
			low[k] = low[k + 1]
	return low
