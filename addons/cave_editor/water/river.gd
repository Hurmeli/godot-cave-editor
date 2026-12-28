class_name CaveRiverCourse
extends RefCounted
## Flowing water along a line of stations: how high its surface is
## there, how wide and deep it runs and how high its banks are. How much water it carries is one
## number, so where it is narrow or shallow it runs fast, as real ones do. It cuts its bed into the
## land (ground) and fills it: a WaterPool that slopes and flows, for a CaveWaterBody, by itself (pool) or
## together with the lakes it comes from and runs into (joined).

## The line is worked out at points this far apart (metres), and the land is its own from REACH
## off its middle on.
const STEP: float = 0.5
const REACH: float = 26.0
## The bed's shape: how flat its middle is, and the share of width times depth that is water.
const FLAT: float = 2.5
const FULL: float = 1.0 - 1.0 / (1.0 + FLAT)
## In its middle it runs this much faster than on the whole, at its edge this share of that.
const MIDDLE: float = 1.25
const EDGE: float = 0.15
## Over this long at both ends it comes to rest (metres), where it does not run into a lake.
const RESTS: float = 9.0
## Carrying nothing given (0), it runs as fast as its slope makes it: on the whole so many m/s times the root of how
## much it falls a metre and its depth to two thirds (Manning's rule, with a stony bed), no slower and no faster than
## this. The slope is that of so far behind each place and so far ahead (metres): water takes a while to gather speed
## and to lose it.
const BY_SLOPE: float = 8.0
const PACES := Vector2(0.5, 3.6)
const GATHERS := Vector2(4.0, 1.0)
## Such a one starts and ends within this (metres): in still water it slows down by itself, its surface being level.
const STARTS: float = 1.5
## The water is white from this fall on (metres down for a metre along), and wholly at the second.
const WHITE := Vector2(0.03, 0.3)
## What falls as steep as FALLS stays white this far on (metres).
const FALLS: float = 0.6
const SEETHES: float = 6.0
## Over the edge of a fall it does not break off at once but bends down, its bed with it: from so far before the edge on
## for each metre it falls, no nearer and no further than this (metres), ever steeper, by this power.
const ROUNDS: float = 0.3
const ROUNDS_IN := Vector2(0.5, 2.5)
const BENDS: float = 2.2
## Before the edge of a fall it draws one over: from this far off (metres) ever faster, up to so fast
## (m/s) at the edge and down the fall, whatever it carries. Nobody swims away from the last three metres.
const DRAWS: float = 8.0
const OVER: float = 4.5
## It breaks white wholly a metre before what falls, and in part from this far off (metres).
const BREAKS: float = 3.0
## Banks whose height is given take no notice of a fall: evened out over this far each way (metres).
const EVENS: float = 5.0
## Banks by the land: at least this far over the water, and this far out for a metre up.
const LIP: float = 0.6
const LEANS: float = 1.15
## How much of a lake's waves runs on it.
const SHELTERED: float = 0.3
## The line is looked up by squares this wide (metres), and this many points either way of theirs.
const SQUARE: float = 4.0
const LOOK: int = 12
## A boulder at size 1 is about this large (metres from its middle).
const BOULDER: float = 1.5
## However low the land beside it, a metre from the water counts as this much over it: so that only
## a strip along it stays bare (Lakes.BANK).
const BARE: float = 0.22

## At each point of the line.
var points := PackedVector2Array()
var ways := PackedVector2Array()
var levels := PackedFloat32Array()
var halves := PackedFloat32Array()
var deeps := PackedFloat32Array()
var speeds := PackedFloat32Array()
var whites := PackedFloat32Array()
## How high the banks are (metres in the world), where the stations say.
var tops := PackedFloat32Array()
## 1 where it runs in a lake: it has no banks there, and only digs.
var stills := PackedFloat32Array()
## The banks go up to the land as it lies there.
var by_land: bool = false
## At its end it goes over an edge (WaterFall), so it does not come to rest there.
var falls_off: bool = false
## Cubic metres a second: as given, or what its slope brings to its end.
var carried: float = 0.0
## Rocks that stand in it, [where, how large (metres from its middle), its size as a model]: white
## water behind them. Set before the water is made.
var rocks: Array[Array] = []
## The land it is on.
var box: Rect2

## For every square within REACH: the point of the line nearest to it, -1 elsewhere.
var _squares := PackedInt32Array()
var _across: int = 0


## `stations`: {at: Vector2, level, wide, deep}, in the order it runs, with "bank" (how high over
## the water) on all or on none, and "still" where it runs in a lake; `carries`: cubic metres a
## second, 0: what its slope brings (BY_SLOPE). `cuts`: it digs its own bed, or
## else (in a cave) the rock is there, and it falls as that does.
func _init(stations: Array[Dictionary], carries: float, falls_off_: bool = false, cuts: bool = true) -> void:
	falls_off = falls_off_
	by_land = not stations[0].has("bank")
	var banks := PackedFloat32Array()
	for k: int in stations.size() - 1:
		var from: Dictionary = stations[k]
		var to: Dictionary = stations[k + 1]
		var before: Vector2 = stations[maxi(k - 1, 0)]["at"]
		var after: Vector2 = stations[mini(k + 2, stations.size() - 1)]["at"]
		var long_here: float = (from["at"] as Vector2).distance_to(to["at"])
		var behind: float = -maxf((from["at"] as Vector2).distance_to(before), 0.01)
		var ahead: float = long_here + maxf((to["at"] as Vector2).distance_to(after), 0.01)
		var count: int = maxi(roundi(long_here / STEP), 1)
		for n: int in count + int(k == stations.size() - 2):
			var t: float = float(n) / count
			var eased: float = smoothstep(0.0, 1.0, t)
			points.append((from["at"] as Vector2).cubic_interpolate_in_time(to["at"], before, after, t, long_here, behind, ahead))
			levels.append(lerpf(from["level"], to["level"], t))
			halves.append(lerpf(from["wide"], to["wide"], eased) * 0.5)
			deeps.append(lerpf(from["deep"], to["deep"], eased))
			banks.append(lerpf(from.get("bank", 0.0), to.get("bank", 0.0), eased))
			stills.append(lerpf(float(from.get("still", false)), float(to.get("still", false)), t))
	var last: int = points.size() - 1
	if cuts:
		_round_edges()
	# How long it takes to come to rest: all the way through the lake it is in.
	var rests: float = RESTS if carries > 0.0 else STARTS
	var head: float = maxf(stills.find(0.0) * STEP, rests)
	var tail: float = maxf((last - stills.rfind(0.0)) * STEP, rests)
	var seethes: float = 0.0
	for k: int in points.size():
		var a: int = maxi(k - 1, 0)
		var b: int = mini(k + 1, last)
		ways.append((points[b] - points[a]).normalized())
		var rest: float = smoothstep(0.0, head, k * STEP) * (1.0 if falls_off else smoothstep(0.0, tail, (last - k) * STEP))
		var whole: float = 2.0 * halves[k] * deeps[k] * FULL
		speeds.append((carries / whole if carries > 0.0 else _by_slope(k)) * rest)
		if k == last or not falls_off:
			carried = carries if carries > 0.0 else maxf(carried, speeds[k] * whole)
		var falls: float = (levels[a] - levels[b]) / maxf(points[a].distance_to(points[b]), 0.1)
		seethes = 1.0 if falls > FALLS else maxf(seethes - STEP / SEETHES, 0.0)
		whites.append(maxf(smoothstep(WHITE.x, WHITE.y, falls), seethes * 0.9))
		if by_land:
			continue
		var top: float = 0.0
		var reach: int = roundi(EVENS / STEP)
		for n: int in range(k - reach, k + reach + 1):
			var one: int = clampi(n, 0, last)
			top += levels[one] + banks[one]
		tops.append(maxf(top / (2 * reach + 1), levels[k] + 0.5))
	var before: float = 0.0 if falls_off else INF
	for k: int in range(last, -1, -1):  # how far it is from here to the next edge
		if k < last:
			before = 0.0 if (levels[k] - levels[k + 1]) / maxf(points[k].distance_to(points[k + 1]), 0.1) > FALLS else before + STEP
		speeds[k] = maxf(speeds[k], lerpf(speeds[k], OVER / MIDDLE, pow(clampf(1.0 - before / DRAWS, 0.0, 1.0), 2.0)))
	for k: int in last:  # it breaks white before the lip, or the fall's top edge shows teeth
		for n: int in range(1, roundi(BREAKS / STEP) + 1):
			whites[k] = maxf(whites[k], whites[mini(k + n, last)] * minf((BREAKS - n * STEP) / (BREAKS - 1.0), 1.0))
	_lay()


## How fast the slope makes it run at a point of the line, on the whole (m/s).
func _by_slope(k: int) -> float:
	var from: int = maxi(k - roundi(GATHERS.x / STEP), 0)
	var to: int = mini(k + roundi(GATHERS.y / STEP), points.size() - 1)
	var far: float = 0.0
	for n: int in range(from, to):
		far += points[n].distance_to(points[n + 1])
	var falls: float = maxf(levels[from] - levels[to], 0.0) / maxf(far, 0.1)
	return clampf(BY_SLOPE * sqrt(falls) * pow(deeps[k], 2.0 / 3.0), PACES.x, PACES.y)


## Bends it down over the edges of its falls.
func _round_edges() -> void:
	var k: int = 0
	while k < levels.size() - 1:
		var foot: int = k
		while foot < levels.size() - 1 and (levels[foot] - levels[foot + 1]) / maxf(points[foot].distance_to(points[foot + 1]), 0.1) > FALLS:
			foot += 1
		if foot == k:
			k += 1
			continue
		var before: float = clampf((levels[k] - levels[foot]) * ROUNDS, ROUNDS_IN.x, ROUNDS_IN.y)
		var first: int = maxi(k - roundi(before / STEP), 0)
		var top: float = levels[first]
		var low: float = levels[foot]
		for n: int in range(first + 1, foot):
			levels[n] = minf(levels[n], top - (top - low) * pow(float(n - first) / (foot - first), BENDS))
		k = foot


## A boulder (Trees' models, `size` times as large) this far along (metres) and left of the middle.
func add_rock(metres: float, left: float, size: float) -> void:
	var k: int = clampi(roundi(metres / STEP), 0, points.size() - 1)
	rocks.append([points[k] + ways[k].orthogonal() * left, size * BOULDER, size])


func _lay() -> void:
	box = Rect2(points[0], Vector2.ZERO)
	for point: Vector2 in points:
		box = box.expand(point)
	box = box.grow(REACH)
	_across = ceili(box.size.x / SQUARE)
	var along_: int = ceili(box.size.y / SQUARE)
	_squares.resize(_across * along_)
	_squares.fill(-1)
	var off := PackedFloat32Array()
	off.resize(_squares.size())
	off.fill(REACH + SQUARE)
	var reach: int = ceili(REACH / SQUARE) + 1
	for k: int in range(0, points.size(), 2):
		var at: Vector2 = (points[k] - box.position) / SQUARE - Vector2.ONE * 0.5
		for j: int in range(maxi(floori(at.y) - reach, 0), mini(floori(at.y) + reach + 2, along_)):
			for i: int in range(maxi(floori(at.x) - reach, 0), mini(floori(at.x) + reach + 2, _across)):
				var away: float = Vector2(i, j).distance_to(at) * SQUARE
				if away < off[j * _across + i]:
					off[j * _across + i] = away
					_squares[j * _across + i] = k


## Where along the line (x, z) is, counted in points, and how far off it; (-1, REACH) if not
## within REACH. Safe on any thread.
func place_at(x: float, z: float) -> Vector2:
	var at := Vector2(x, z)
	if not box.has_point(at):
		return Vector2(-1.0, REACH)
	var square: Vector2 = (at - box.position) / SQUARE
	var guess: int = _squares[int(square.y) * _across + int(square.x)]
	if guess < 0:
		return Vector2(-1.0, REACH)
	var nearest: float = INF
	var found: int = guess
	for k: int in range(maxi(guess - LOOK, 0), mini(guess + LOOK + 1, points.size())):
		var away: float = at.distance_squared_to(points[k])
		if away < nearest:
			nearest = away
			found = k
	if nearest >= REACH * REACH:
		return Vector2(-1.0, REACH)
	var ahead: float = clampf((at - points[found]).dot(ways[found]) / STEP, -0.5, 0.5)
	return Vector2(clampf(found + ahead, 0.0, points.size() - 1.0), sqrt(nearest))


## A value of the line (levels, halves ...) at a place along it.
func along(table: PackedFloat32Array, place: float) -> float:
	var k: int = mini(floori(place), table.size() - 2)
	return lerpf(table[k], table[k + 1], place - k)


## How high its surface is at (x, z), in it and on its banks; NAN elsewhere, and where it runs in a lake.
func level_at(x: float, z: float) -> float:
	var at: Vector2 = place_at(x, z)
	return along(levels, at.x) if at.x >= 0.0 and along(stills, at.x) <= 0.5 else NAN


## How far (x, z) is from the river's edge (metres; less than 0: in it).
func off(x: float, z: float) -> float:
	var at: Vector2 = place_at(x, z)
	return at.y - along(halves, at.x) if at.x >= 0.0 else REACH


## Whether (x, z) is in the river itself, not in a lake it runs through.
func runs_at(x: float, z: float) -> bool:
	var at: Vector2 = place_at(x, z)
	return at.x >= 0.0 and at.y < along(halves, at.x) and along(stills, at.x) <= 0.5


## The ground at (x, z), given the land there without the river.
func ground(x: float, z: float, land: float) -> float:
	var at: Vector2 = place_at(x, z)
	if at.x < 0.0:
		return land
	var half: float = along(halves, at.x)
	var level: float = along(levels, at.x)
	var still: float = along(stills, at.x)
	var u: float = at.y / half
	if u < 1.0:
		var bed: float = level - along(deeps, at.x) * (1.0 - pow(u, FLAT))
		return lerpf(bed, minf(bed, land), still)
	# The bank: soon as high as it is to be, then over into the land.
	var out: float = at.y - half
	var bank: float
	if by_land:
		var top: float = maxf(land, level + LIP)
		bank = lerpf(level, top, smoothstep(0.0, 1.5 + (top - level) * LEANS, out))
	else:
		var top: float = along(tops, at.x)
		bank = lerpf(level, top, smoothstep(0.0, 1.5 + (top - level) * 0.5, out)) + out * 0.04
	bank = lerpf(bank, land, smoothstep(REACH * 0.35, REACH - half, out))
	return lerpf(bank, land, still)


## Its water alone, over this box: `level` its lowest. In the world's x and z.
func pool(over: Rect2, cell: float) -> WaterPool:
	var water: WaterPool = _empty(over, cell, Array(levels).min())
	for j: int in water.along:
		for i: int in water.across:
			var c: Vector2 = water.middle(i, j)
			var at: Vector2 = place_at(c.x, c.y)
			if at.x < 0.0:
				continue
			var half: float = along(halves, at.x)
			var u: float = at.y / half
			var k: int = j * water.across + i
			water.rises[k] = along(levels, at.x) - water.level
			water.depths[k] = along(deeps, at.x) * (1.0 - pow(u, FLAT)) if u < 1.0 else -clampf((at.y - half) * 0.5, 0.001, 1.0)
			_run(water, k, c, at)
	return water


## Its water together with that of the lakes it comes from and runs into, `level` the lowest's.
## `lakes` lie on one grid; `height` is the ground's with the river in it.
func joined(lakes: Array[WaterPool], height: Callable) -> WaterPool:
	var cell: float = lakes[0].cell
	var over: Rect2 = box
	var lowest: float = Array(levels).min()
	for lake: WaterPool in lakes:
		over = over.merge(lake.box())
		lowest = minf(lowest, lake.level)
	var low: Vector2 = lakes[0].corner + ((over.position - lakes[0].corner) / cell).floor() * cell
	var water: WaterPool = _empty(Rect2(low, ((over.end - low) / cell).ceil() * cell), cell, lowest)
	for lake: WaterPool in lakes:
		var from := Vector2i(((lake.corner - low) / cell).round())
		for j: int in lake.along:
			for i: int in lake.across:
				var k: int = (from.y + j) * water.across + from.x + i
				water.rises[k] = lake.level - lowest
				water.depths[k] = maxf(water.depths[k], lake.depths[j * lake.across + i])
	var first := Vector2i(((box.position - low) / cell).floor())
	var end := Vector2i(((box.end - low) / cell).ceil())
	for j: int in range(maxi(first.y, 0), mini(end.y, water.along)):
		for i: int in range(maxi(first.x, 0), mini(end.x, water.across)):
			var c: Vector2 = water.middle(i, j)
			var at: Vector2 = place_at(c.x, c.y)
			if at.x < 0.0:
				continue
			var k: int = j * water.across + i
			var still: float = along(stills, at.x)
			var half: float = along(halves, at.x)
			var u: float = at.y / half
			# Beside its mouth the lake's own water stays.
			if still <= 0.5 and (u < 1.0 or water.depths[k] <= 0.0):
				var level: float = along(levels, at.x)
				var deep: float = level - float(height.call(c.x, c.y))
				water.rises[k] = level - lowest
				water.depths[k] = clampf(deep, 0.01, WaterPool.DEEPEST) if u < 1.0 else clampf(minf(deep, (half - at.y) * BARE), -1.0, -0.001)
			water.opens[k] = lerpf(SHELTERED, 1.0, maxf(still, smoothstep(1.0, 2.0, u) * float(still > 0.0)))
			if water.depths[k] > 0.0:
				_run(water, k, c, at)
	return water


func _empty(over: Rect2, cell: float, level: float) -> WaterPool:
	var water := WaterPool.new()
	water.level = level
	water.corner = over.position
	water.cell = cell
	water.across = roundi(over.size.x / cell)
	water.along = roundi(over.size.y / cell)
	var count: int = water.across * water.along
	water.depths.resize(count)
	water.depths.fill(-1.0)
	water.rises.resize(count)
	water.flows.resize(count)
	water.whites.resize(count)
	water.opens.resize(count)
	water.opens.fill(1.0)
	return water


## The current and the white water in a cell whose middle c lies at this place.
func _run(water: WaterPool, cell: int, c: Vector2, at: Vector2) -> void:
	var u: float = at.y / along(halves, at.x)
	if u >= 1.0:
		return
	var k: int = roundi(at.x)
	water.flows[cell] = ways[k] * along(speeds, at.x) * MIDDLE * lerpf(1.0, EDGE, u * u)
	water.whites[cell] = clampf(along(whites, at.x) + _behind_rocks(c, k), 0.0, 1.0)


## Tells a pool with this river in it where along its course each cell is (WaterPool.courses), counted by
## when what runs there comes by: a pattern laid out by that runs down it for ever without a seam, drawn
## out where it is fast. Nowhere more than twice as fast or slow as its usual pace, or it would be drawn
## out to threads.
func lay_courses(water: WaterPool) -> void:
	var sorted: Array = Array(speeds)
	sorted.sort()
	water.pace = maxf(sorted[floori(sorted.size() * 0.5)] * MIDDLE, 0.1)
	var far := PackedFloat32Array([0.0])
	for k: int in points.size() - 1:
		far.append(far[k] + points[k].distance_to(points[k + 1]) / clampf((speeds[k] + speeds[k + 1]) * 0.5 * MIDDLE / water.pace, 0.5, 2.0))
	water.courses.resize(water.depths.size())
	for k: int in water.courses.size():
		var c: Vector2 = water.middle(k % water.across, floori(float(k) / water.across))
		var at: Vector2 = place_at(c.x, c.y)
		if at.x >= 0.0:
			water.courses[k] = Vector2(along(far, at.x), -ways[roundi(at.x)].cross(c - points[roundi(at.x)]))


## White water round a rock, and in a tail behind it.
func _behind_rocks(at: Vector2, k: int) -> float:
	var most: float = 0.0
	for rock: Array in rocks:
		var away: Vector2 = at - (rock[0] as Vector2)
		var large: float = rock[1]
		if away.length_squared() > large * large * 60.0:
			continue
		var ahead: float = away.dot(ways[k])
		var aside: float = absf(away.cross(ways[k]))
		if ahead < -large * 1.3 or ahead > large * 7.0:
			continue
		var tail: float = 1.0 - smoothstep(0.0, large * 7.0, ahead)
		most = maxf(most, tail * (1.0 - smoothstep(large * 0.6, large * 1.4, aside)) * clampf(speeds[k] / 2.0, 0.0, 1.0))
	return most
