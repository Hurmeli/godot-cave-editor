class_name CaveLayoutCheck
extends RefCounted
## A quick check of a drawn cave's shapes before baking:
## it reads the rooms, passages and paint groups under a CaveRock directly and lists
## likely problems in a second or two, where a bake and a walk take minutes. For whoever
## places shapes by numbers without seeing them, and for whoever draws one: the CaveRock's Bake
## warns with the quick part, its Check button runs all of it, and
## addons/cave_editor/caves/check_caves.gd runs it headless.
##
## quick() (no sampling, instant):
##   slope    a passage stretch steeper than MAX_SLOPE_DEGREES
##   narrow   a passage stretch with less walkable floor than MIN_WIDTH wide gives
##            (its flat floor, or the part of a round one flatter than CaveLayout.MAX_SLOPE)
##   low      a passage stretch or a room lower than CaveLayout.MIN_CLEAR
##   tilted   a room turned other than round the vertical (its node rotated): its floor
##            slopes as much
##   step     a passage end above or below the floor of the room, painted air or
##            passage it joins, by more than STEP
##   port     an open passage end under the grass (CaveRock.ports): a note, as a port
##            is how caves are joined; a warning when it stops short of another shape
##   unreached floors that cannot be walked to from the entrance (CaveMap: floors more
##            than CaveMap.CLIMB apart do not join), or no way in at all; a note where they lie
##            deep under water or lava (a canal), or are a river's bed
##   clip     a passage whose wall meets another shape's air though neither ends in
##            the other (a hole in a wall); a note when its floor runs through it (a
##            crossing). Rooms and paint groups overlapping each other are not checked
##   pillar   a CavePillar that stands in no room; one in the way of a passage; a gap
##            under PILLAR_GAP between one and a wall or another (a note)
##   channel  a CaveChannel that cuts nothing: under no room, of one point, or beside its room
##   shaft    where a passage goes up or down too steeply to walk (CavePassage, Shafts): a note;
##            a warning where it is narrower than MIN_SHAFT or ends just under the grass
## thin_rock() (samples the shapes without noise, on a 1 m grid; about 1 to 3 s):
##   thin     rock thinner than the cave's min_wall plus NOISE_MARGIN between shapes,
##            or between a shape and the grass, where their air is far apart by any way
##            round (CaveWallCheck: so a passage's own mouth into a room is not
##            counted); named after the two shapes nearest it
##
## What keeps one from walking down a passage (slope, narrow, low, step, a tight frame) is a note where a CaveRiver runs
## in it.
##
## Each finding: {kind, text, position (the CaveRock's space), note (true for what is
## fine if meant)}.

## The narrowest passage a creature walks at the default roughness.
const MIN_WIDTH: float = 2.8
## What a frame has to leave open (CaveFrame), in metres: a creature (CaveSettings.WALKER_RADIUS) does not get through 1.9 m, but does through 2.1.
const FRAME_OPEN := Vector2(2.0, 2.0)
## A shaft narrower than this may be pinched shut by the rock's noise.
const MIN_SHAFT: float = 1.4
## A passage end this much above or below the floor it joins is a step or a drop (the
## navmesh climbs NAV_MAX_CLIMB).
const STEP: float = 0.5
## Spacing passages are read at, in metres.
const SAMPLE: float = 0.5
## Grid of the thin rock check, in metres.
const CELL: float = 1.0
## The rock's noise thins walls: the bakes of the demos found 1.8 m where the shapes
## without noise leave 2.3 to 2.5 m. So the check without noise asks this much more.
const NOISE_MARGIN: float = 0.5
## A passage may come through a room's wall this much above its floor: the noise and the
## blends make a slope of it (0.5 and 0.6 m are walked in chasm_1 and river_cave; 1.1 m broke
## the path in the first draft of room_shapes).
const WALL_STEP: float = 0.7
## An open end this close to another shape probably meant to join it.
const NEAR_MISS: float = 3.0
## Thin spots between the same two shapes this close together are one finding.
const GATHER: float = 6.0
## A pillar this near a wall or another pillar, but clear of it, leaves a gap hardly anything
## gets through.
const PILLAR_GAP: float = 1.5
## Nearer than this they run together: the blends and the noise fill what is left.
const PILLAR_MEETS: float = 0.2
## Steepest a passage may get. Creatures' navmesh walks 45 degrees and the player 50, but
## the rock's noise makes parts of a slope steeper than the curve; the 27 degrees at the
## top of branch_demo walks. Generated caves keep to CaveLayout.MAX_SLOPE (23 degrees).
const MAX_SLOPE_DEGREES: float = 35.0


## Everything: quick() and thin_rock().
static func run(rock: CaveRock) -> Array[Dictionary]:
	var found: Array[Dictionary] = quick(rock)
	found.append_array(thin_rock(rock))
	return found


## The checks that need no sampling (see the top).
static func quick(rock: CaveRock) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	_prepared.clear()
	for passage: CavePassage in CaveMap.passages(rock):
		var walked: Array[Dictionary] = _passage_stretches(rock, passage)
		walked.append_array(_tight_frames(rock, passage))
		found.append_array(_as_a_bed(walked) if _is_a_bed(rock, passage) else walked)
		found.append_array(_shafts(rock, passage))
	for room: CaveRoom in CaveMap.rooms(rock):
		var up: Vector3 = CaveMap.to_rock(room, rock).basis.y.normalized()
		var tilt: float = rad_to_deg(acos(clampf(up.dot(Vector3.UP), -1.0, 1.0)))
		if tilt > 1.0:
			found.append(_finding("tilted", room.middle(), false,
					"%s is tilted %.0f degrees (its node is turned other than round the vertical), so its floor slopes as much: turn it round the vertical only" % [
					_label(rock, room), tilt]))
		if room.clear_height() < CaveLayout.MIN_CLEAR:
			found.append(_finding("low", room.middle(), false,
					"%s: %.1f m high, lower than %.1f m (CaveLayout.MIN_CLEAR)" % [_label(rock, room), room.clear_height(), CaveLayout.MIN_CLEAR]))
		found.append_array(_room_sides(rock, room))
	found.append_array(_ends(rock))
	found.append_array(_unreached(rock))
	found.append_array(_clips(rock))
	found.append_array(_pillars(rock))
	found.append_array(_channels(rock))
	return found


## Whether a river runs in a passage: nobody has to walk there.
static func _is_a_bed(rock: CaveRock, passage: CavePassage) -> bool:
	for river: Node in rock.find_children("*", "CaveRiver", true, false):
		if river.get_node_or_null((river as CaveRiver).bed) == passage:
			return true
	return false


static func _as_a_bed(found: Array[Dictionary]) -> Array[Dictionary]:
	for finding: Dictionary in found:
		finding["note"] = true
		finding["text"] += ": a river's bed (fine if nobody is to walk there)"
	return found


## Channels that cut no floor.
static func _channels(rock: CaveRock) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	for node: Node in rock.find_children("*", "CaveChannel", true, false):
		var channel := node as CaveChannel
		var room: CaveRoom = channel.room()
		var why: String = ""
		if room == null or room.fill:
			why = "is not under a room: move it under the CaveRoom whose floor it is to cut"
		elif channel.line().is_empty():
			why = "has fewer than two points: add where the water left"
		else:
			room.prepare(CaveMap.to_rock(room, rock))
			if not Array(channel.line()).any(func(at: Vector2) -> bool: return room.outline_distance(at) < 0.0):
				why = "lies beside its room %s: it cuts nothing" % _label(rock, room)
		if why != "":
			found.append(_finding("channel", CaveMap.to_rock(channel, rock) * (channel.curve.get_point_position(0)
					if channel.curve != null and channel.curve.point_count > 0 else Vector3.ZERO), false, "%s %s" % [_label(rock, channel), why]))
	return found


## A passage's shafts: what each is, and where one is too narrow or ends just under the grass.
static func _shafts(rock: CaveRock, passage: CavePassage) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	var to_rock: Transform3D = CaveMap.to_rock(passage, rock)
	var length: float = passage.curve.get_baked_length()
	for span: Vector2 in passage.shaft_spans():
		var from: Vector3 = to_rock * passage.curve.sample_baked(span.x, true)
		var to: Vector3 = to_rock * passage.curve.sample_baked(span.y, true)
		var label: String = "%s, %.0f to %.0f m along" % [_label(rock, passage), span.x, span.y]
		found.append(_finding("shaft", from.lerp(to, 0.5), true, "%s: a shaft going %s %.1f m, to %s (nobody walks it: fine if meant)" % [
				label, "up" if to.y > from.y else "down", absf(to.y - from.y), _where(to)]))
		var least: float = INF
		var least_at := Vector3.ZERO
		for k: int in ceili((span.y - span.x) / SAMPLE) + 1:
			var offset: float = minf(span.x + k * SAMPLE, span.y)
			var size: Vector2 = passage.size_at(offset)
			if minf(size.x, size.y) < least:
				least = minf(size.x, size.y)
				least_at = to_rock * passage.curve.sample_baked(offset, true)
		if least < MIN_SHAFT - 0.05:
			found.append(_finding("shaft", least_at, false, "%s: only %.1f m across at %s: the rock's noise may pinch it shut (%.1f m stays open)" % [
					label, least, _where(least_at), MIN_SHAFT]))
		for end: Array in [[from, span.x <= 0.0], [to, span.y >= length - 1e-3]]:
			var at: Vector3 = end[0]
			if end[1] and at.y > -rock.min_wall and at.y < 1.0:
				found.append(_finding("shaft", at, false, "%s ends %.1f m %s the grass at %s: thin rock or a ragged hole there (take it 2 m over the grass, or leave %.0f m of rock)" % [
						label, absf(at.y), "under" if at.y < 0.0 else "over", _where(at), ceilf(rock.min_wall)]))
	return found


## Pillars in no room, in the way, or with a gap beside them too narrow for anyone.
static func _pillars(rock: CaveRock) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	var standing: Array[CavePillar] = CaveMap.pillars(rock)
	for node: Node in rock.find_children("*", "CavePillar", true, false):
		if not node in standing:
			found.append(_finding("pillar", CaveMap.to_rock(node, rock).origin, false,
					"%s stands in no room: move it over a room's floor (it is left out of the bake)" % _label(rock, node)))
	if standing.is_empty():
		return found
	# A passage listed after the pillar's room cuts through the pillar; one listed before does not.
	var order: Array = rock.shapes().map(func(entry: Array) -> Object: return entry[0])
	for pillar: CavePillar in standing:
		for passage: CavePassage in CaveMap.passages(rock):
			if not pillar.is_built() and order.find(passage) > order.find(pillar):
				continue
			var to_cave: Transform3D = CaveMap.to_rock(passage, rock)
			var length: float = passage.curve.get_baked_length()
			for k: int in ceili(length / SAMPLE) + 1:
				var offset: float = minf(k * SAMPLE, length)
				var at: Vector3 = to_cave * passage.curve.sample_baked(offset, true)
				if pillar.distance(at + Vector3.UP, 0.0) < 0.5:
					found.append(_finding("pillar", at, false, "%s stands in the way of %s at %s: move it%s" % [
							_label(rock, pillar), _label(rock, passage), _where(at),
							"" if pillar.is_built() else ", or put the passage after the room in the tree (then it cuts through)"]))
					break
	for n: int in standing.size():
		var pillar: CavePillar = standing[n]
		# Round it at about the height of one's chest: how far off is the nearest wall, or a pillar
		# listed after it?
		var least: float = PILLAR_GAP
		var least_at := Vector3.ZERO
		var beside: String = ""
		var y: float = pillar.floor_and_roof().x + 1.2
		for q: Vector2 in pillar.ring_at(y, 32):
			var p := Vector3(q.x, y, q.y)
			var inside: float = INF
			for room: CaveRoom in pillar.holders():
				inside = minf(inside, room.wall_distance(CaveMap.to_rock(room, rock).affine_inverse() * p))
			if -inside > PILLAR_MEETS and -inside < least:
				least = -inside
				least_at = p
				beside = "the wall"
			for m: int in range(n + 1, standing.size()):
				var off: float = standing[m].distance(p, 0.0)
				if off > PILLAR_MEETS and off < least and inside < 0.0:
					least = off
					least_at = p
					beside = _label(rock, standing[m])
		# Only a gap: one side of a pillar that runs into the wall is near it too.
		if beside != "" and not _runs_into(rock, pillar, y, standing, n):
			found.append(_finding("pillar", least_at, true, "%s leaves a gap of only %.1f m to %s at %s (fine if meant; nearer, they run together)" % [
					_label(rock, pillar), least, beside, _where(least_at)]))
	return found


## Does a pillar run into a wall or another pillar at a height?
static func _runs_into(rock: CaveRock, pillar: CavePillar, y: float, standing: Array[CavePillar], own: int) -> bool:
	for q: Vector2 in pillar.ring_at(y, 32):
		var p := Vector3(q.x, y, q.y)
		var inside: float = INF
		for room: CaveRoom in pillar.holders():
			inside = minf(inside, room.wall_distance(CaveMap.to_rock(room, rock).affine_inverse() * p))
		if inside > -PILLAR_MEETS:
			return true
		for m: int in standing.size():
			if m != own and standing[m].distance(p, 0.0) < PILLAR_MEETS:
				return true
	return false


## Where a room whose points have heights of their own has a floor too steep to walk, or a side
## too low for creatures (which may be meant: a player crouches and crawls).
static func _room_sides(rock: CaveRock, room: CaveRoom) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	var worst: Dictionary = room.extremes()
	if worst.is_empty():
		return found
	if worst["steepest"] > MAX_SLOPE_DEGREES:
		found.append(_finding("steep", worst["steepest_at"], false, "%s's floor is %.0f degrees steep at %s (over %.0f)" % [
				_label(rock, room), worst["steepest"], _where(worst["steepest_at"]), MAX_SLOPE_DEGREES]))
	if worst["lowest"] < CaveLayout.MIN_CLEAR and room.clear_height() >= CaveLayout.MIN_CLEAR:
		found.append(_finding("low", worst["lowest_at"], true, "%s is %.1f m high at %s, lower than %.1f m: creatures do not go in there (fine if meant)" % [
				_label(rock, room), maxf(worst["lowest"], 0.0), _where(worst["lowest_at"]), CaveLayout.MIN_CLEAR]))
	return found


## Thin rock between shapes and under the grass, from the shapes sampled without noise
## (see the top). Thinnest first.
static func thin_rock(rock: CaveRock, cell: float = CELL) -> Array[Dictionary]:
	var shapes: Array = rock.shapes()
	var noise: FastNoiseLite = CaveField.make_noise(rock.noise_seed, rock.noise_wavelength, rock.style)
	var field: CaveField = CaveField.sample(shapes, cell, noise, 0.0)  # prepares the shapes
	field.starts = rock.starts()
	field.fill_pockets(CaveBaker.POCKET_VOLUME)
	var limit: float = rock.min_wall + NOISE_MARGIN
	# The wall check's places, thinnest first, gathered into one finding per pair of
	# shapes within GATHER of each other.
	var kept: Array[Dictionary] = []
	# A bridge, an arch or a column is thin rock on purpose: places in a passage's
	# bridge rock are left out (so is thin rock right under a bridged tunnel's floor), and those in a pillar.
	var decks: Array[CavePassage.Deck] = []
	var columns: Array[CavePillar] = []
	for entry: Array in shapes:
		if entry[0] is CavePassage.Deck:
			decks.append(entry[0])
		elif entry[0] is CavePillar:
			columns.append(entry[0])
	for place: Dictionary in CaveWallCheck.find_thin_rock(field, limit):
		var at: Vector3 = place["position"]
		if decks.any(func(deck: CavePassage.Deck) -> bool: return deck.distance(at, 0.0) < cell) \
				or columns.any(func(column: CavePillar) -> bool: return column.distance(at, 0.0) < cell):
			continue
		var between: String = " and ".join(_nearest_two(rock, shapes, at))
		var same: Dictionary = {}
		for other: Dictionary in kept:
			if other["between"] == between and (other["position"] as Vector3).distance_to(at) <= GATHER:
				same = other
				break
		if same.is_empty():
			kept.append({"position": at, "thickness": place["thickness"], "between": between, "spots": 1})
		else:
			same["spots"] += 1
	var found: Array[Dictionary] = []
	for place: Dictionary in kept:
		var spots: int = place["spots"]
		found.append(_finding("thin", place["position"], false, "Rock %.1f m thick (without the noise; under %.1f m) at %s%s, between %s" % [
				place["thickness"], limit, _where(place["position"]),
				" and %d spot(s) round it" % (spots - 1) if spots > 1 else "", place["between"]]))
	return found


## The floors that cannot be walked to from the entrance, one finding per group of them
## joined to each other, named after the shapes they are in.
static func _unreached(rock: CaveRock) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	var map: CaveMap = CaveMap.floors(rock)
	if map.points.is_empty():
		return found
	var entrance: int = map.find_entrance(rock, true)
	if entrance < 0:
		found.append(_finding("unreached", Vector3.ZERO, false,
				"No way in: no Start marker, nothing reaching the grass and no port"))
		return found
	var hops: PackedInt32Array = map.hops_from(entrance)[0]
	found.append_array(_shut_in(rock, map, hops))
	var group := PackedInt32Array()  # per floor: its group of unreached floors, or -1
	group.resize(map.points.size())
	group.fill(-1)
	var groups: Array[PackedInt32Array] = []
	for n: int in map.points.size():
		if hops[n] >= 0 or group[n] >= 0:
			continue
		var members := PackedInt32Array([n])
		group[n] = groups.size()
		var head: int = 0
		while head < members.size():
			for m: int in map.links[members[head]]:
				if hops[m] < 0 and group[m] < 0:
					group[m] = groups.size()
					members.append(m)
			head += 1
		groups.append(members)
	for members: PackedInt32Array in groups:
		var names := PackedStringArray()
		var deep: float = INF
		var beds: int = 0  # how many of them are rivers' beds
		for entry: Array in map.room_floors:
			if members.has(entry[1]):
				names.append(_label(rock, entry[0]))
				deep = minf(deep, _liquid_over(rock, entry[0], map.points[entry[1]]))
		for entry: Array in map.passage_runs:
			for n: int in range(entry[1], entry[2]):
				if members.has(n):
					names.append(_label(rock, entry[0]))
					deep = 0.0
					beds += int(_is_a_bed(rock, entry[0]))
					break
		if names.is_empty():
			deep = 0.0
			names.append("painted air")
		var at: Vector3 = map.points[members[0]]
		if deep > ShallowNavmesh.WADES:
			found.append(_finding("unreached", at, true, "%s at %s: nobody walks on its floor, %.1f m under water or lava (fine if meant)" % [
					", ".join(names), _where(at), deep]))
			continue
		if beds > 0 and beds == names.size():
			found.append(_finding("unreached", at, true, "%s at %s: nobody walks there: a river's bed (fine if meant)" % [", ".join(names), _where(at)]))
			continue
		found.append(_finding("unreached", at, false, "%s at %s: %d floor(s) cannot be walked to from the entrance at %s (a drop or a step of more than %.1f m on the way, or not joined)" % [
				", ".join(names), _where(at), members.size(), _where(map.points[entrance]), CaveMap.CLIMB]))
	return found


## How deep a room's floor at a place is under water or lava to be poured into that room; 0: there is none.
static func _liquid_over(rock: CaveRock, room: CaveRoom, at: Vector3) -> float:
	var to_rock: Transform3D = CaveMap.to_rock(room, rock)
	room.prepare(to_rock)
	var deep: float = 0.0
	for node: Node in rock.find_children("*", "CaveWater", true, false):
		var top: Vector3 = CaveMap.to_rock(node, rock).origin
		var local: Vector3 = to_rock.affine_inverse() * top
		if room.outline_distance(Vector2(local.x, local.z)) < 0.0 and local.y < room.clear_height():
			deep = maxf(deep, top.y - at.y)
	return deep


## Rooms whose air is said to be shut in over their water (CaveWater.shut_in), but which one walks to.
static func _shut_in(rock: CaveRock, map: CaveMap, hops: PackedInt32Array) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	for node: Node in rock.find_children("*", "CaveWater", true, false):
		if not (node as CaveWater).shut_in:
			continue
		var at: Vector3 = CaveMap.to_rock(node, rock).origin
		for entry: Array in map.room_floors:
			var room: CaveRoom = entry[0]
			var to_rock: Transform3D = CaveMap.to_rock(room, rock)
			room.prepare(to_rock)
			var local: Vector3 = to_rock.affine_inverse() * at
			if hops[entry[1]] >= 0 and room.outline_distance(Vector2(local.x, local.z)) < 0.0 and absf(local.y) < room.clear_height():
				found.append(_finding("shut in", at, false, "%s: its air is said to be shut in, but one can walk to %s: the water higher up would come down that way (close it, or clear shut_in)" % [
						_label(rock, node), _label(rock, room)]))
	return found


## Passages whose walls meet another shape's air where neither ends in the other.
static func _clips(rock: CaveRock) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	var all_passages: Array[CavePassage] = CaveMap.passages(rock)
	var others: Array[Node] = []
	for room: CaveRoom in CaveMap.rooms(rock):  # prepared
		others.append(room)
	for paint: Node in CaveMap.shapes_of(rock, "CavePaint"):
		others.append(paint)
	for passage: CavePassage in all_passages:
		passage.prepare(CaveMap.to_rock(passage, rock))
	for n: int in all_passages.size():
		var passage: CavePassage = all_passages[n]
		var candidates: Array[Node] = others.duplicate()
		candidates.append_array(all_passages.slice(n + 1))
		for other: Node in candidates:
			if other is CavePaint:
				if not _paint_box(rock, other).grow(1.0).intersects(passage.bounds(Transform3D.IDENTITY)):
					continue
				_ready_paint(rock, other)
			if _joined(rock, passage, other) or (other is CavePassage and _joined(rock, other, passage)):
				continue
			var meet: Array = _meeting(rock, passage, other)
			if meet.is_empty():
				continue
			var at: Vector3 = meet[0]
			if meet[1]:
				found.append(_finding("clip", at, true, "%s runs through %s at %s (a crossing: fine if meant)" % [
						_label(rock, passage), _label(rock, other), _where(at)]))
			else:
				found.append(_finding("clip", at, false, "%s's wall meets the air of %s at %s, though neither ends in the other: a hole in the wall (move them %.0f m apart, or end the passage in it)" % [
						_label(rock, passage), _label(rock, other), _where(at), CaveLayout.WALL_MARGIN]))
	return found


## Does one of the passage's ends join the other shape (recorded, or inside it)?
static func _joined(rock: CaveRock, passage: CavePassage, other: Node) -> bool:
	var to_rock: Transform3D = CaveMap.to_rock(passage, rock)
	for end: int in [0, passage.curve.point_count - 1]:
		var which: int = 0 if end == 0 else 1
		var at: Vector3 = to_rock * passage.curve.get_point_position(end)
		var holder: Node = passage.joined_to(which) if passage.has_joins() and not passage.join_lost(which) else null
		if holder == null:
			holder = CaveMap.holder_at(rock, at, passage)
		if holder == other:
			return true
		if other is CavePassage and (other as CavePassage).distance(at + Vector3.UP, 0.0) < 0.0:
			return true  # end to end
	return false


## Where a passage's air meets another shape's (without noise): [the first place, whether
## its floor runs inside the other], or [] if they do not meet. Read every SAMPLE along
## the passage, at its floor and round its cross-section; both prepared.
static func _meeting(rock: CaveRock, passage: CavePassage, other: Node) -> Array:
	var to_rock: Transform3D = CaveMap.to_rock(passage, rock)
	var length: float = passage.curve.get_baked_length()
	var count: int = maxi(1, ceili(length / SAMPLE))
	# Air within this of the wall opens it (the blend); a passage's distance is only a
	# bound, so for one only real overlap counts.
	var touch: float = 0.0 if other is CavePassage else 0.25
	var first: Vector3 = Vector3.INF
	for k: int in count + 1:
		var offset: float = length * k / count
		var floor_at: Vector3 = to_rock * passage.curve.sample_baked(offset, true)
		if other.call("distance", floor_at + Vector3.UP, 0.0) < 0.0:
			return [floor_at, true]
		if first == Vector3.INF:
			for point: Vector3 in passage._ring(offset):
				var at: Vector3 = to_rock * point
				if other.call("distance", at, 0.0) < touch:
					first = at
					break
	return [] if first == Vector3.INF else [first, false]


## The paint groups prepared during this check: their distance lattice takes up to a
## second, so a group is prepared only when a passage comes near it.
static var _prepared: Dictionary[CavePaint, bool] = {}


static func _ready_paint(rock: CaveRock, paint: CavePaint) -> void:
	if not _prepared.has(paint):
		paint.prepare(CaveMap.to_rock(paint, rock))
		_prepared[paint] = true


## A paint group's painted air, in the rock's space.
static func _paint_box(rock: CaveRock, paint: CavePaint) -> AABB:
	var box: AABB = paint.painted_box()
	box.position += CaveMap.to_rock(paint, rock).origin
	return box


## One line per finding, for the Output panel or a log.
static func describe(found: Array[Dictionary]) -> PackedStringArray:
	var lines := PackedStringArray()
	for finding: Dictionary in found:
		lines.append(("note: " if finding["note"] else "") + String(finding["text"]))
	return lines


## Are there findings other than notes?
static func has_problems(found: Array[Dictionary]) -> bool:
	return found.any(func(finding: Dictionary) -> bool: return not finding["note"])


## The stretches of a passage that are too steep, too narrow or too low, one finding per
## stretch and kind, with its worst value.
static func _passage_stretches(rock: CaveRock, passage: CavePassage) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	var curve: Curve3D = passage.curve
	var to_rock: Transform3D = CaveMap.to_rock(passage, rock)
	var length: float = curve.get_baked_length()
	var count: int = maxi(1, ceili(length / SAMPLE))
	var label: String = _label(rock, passage)
	# Per kind: where the stretch under way started (-1 for none) and its worst value.
	var start: Dictionary[String, float] = {"slope": -1.0, "narrow": -1.0, "low": -1.0}
	var worst: Dictionary[String, float] = {"slope": 0.0, "narrow": INF, "low": INF}
	var worst_at: Dictionary[String, Vector3] = {"slope": Vector3.ZERO, "narrow": Vector3.ZERO, "low": Vector3.ZERO}
	var floor_needed: float = walkable_floor(Vector4(MIN_WIDTH, 3.0, 0.0, 1.0))
	var previous: Vector3 = to_rock * curve.sample_baked(0.0, true)
	for k: int in count + 1:
		var offset: float = length * k / count
		var at: Vector3 = to_rock * curve.sample_baked(offset, true)
		var shape: Vector4 = passage.shape_at(offset)
		var shaft: bool = passage.is_shaft_at(offset)  # not walked: _shafts
		var values: Dictionary[String, float] = {
			"slope": _slope(previous, at) if k > 0 else 0.0,
			"narrow": walkable_floor(shape),
			"low": shape.y,
		}
		var bad: Dictionary[String, bool] = {
			"slope": values["slope"] > tan(deg_to_rad(MAX_SLOPE_DEGREES)) + 0.01,
			"narrow": values["narrow"] < floor_needed - 0.05,
			"low": values["low"] < CaveLayout.MIN_CLEAR - 0.05,
		}
		previous = at
		for kind: String in start:
			var is_worse: bool = values[kind] > worst[kind] if kind == "slope" else values[kind] < worst[kind]
			if shaft:
				bad[kind] = false
			if bad[kind]:
				if start[kind] < 0.0:
					start[kind] = maxf(offset - (SAMPLE if kind == "slope" else 0.0), 0.0)
				if is_worse:
					worst[kind] = values[kind]
					worst_at[kind] = at
			if start[kind] >= 0.0 and (not bad[kind] or k == count):
				var span := Vector2(start[kind], offset if bad[kind] else maxf(offset - SAMPLE, start[kind]))
				# Too steep right beside a shaft: the bend into it, which nobody walks either.
				if kind != "slope" or not (passage.is_shaft_at(span.x - SAMPLE) or passage.is_shaft_at(span.y + SAMPLE)):
					found.append(_stretch(label, kind, span, worst[kind], worst_at[kind], floor_needed))
				start[kind] = -1.0
				worst[kind] = 0.0 if kind == "slope" else INF
	return found


## The frames in a passage that what walks there does not fit through: one finding, with the tightest.
static func _tight_frames(rock: CaveRock, passage: CavePassage) -> Array[Dictionary]:
	var tight: CaveFrame.Frame = null
	var count: int = 0
	for frame: CaveFrame.Frame in CaveFrame.of(rock, passage):
		var open: Vector2 = CaveFrame.opening(frame, passage)
		if open.x >= FRAME_OPEN.x and open.y >= FRAME_OPEN.y:
			continue
		count += 1
		var least: Vector2 = CaveFrame.opening(tight, passage) if tight != null else open + Vector2.ONE
		if minf(open.x - FRAME_OPEN.x, open.y - FRAME_OPEN.y) < minf(least.x - FRAME_OPEN.x, least.y - FRAME_OPEN.y):
			tight = frame
	if tight == null:
		return []
	var open: Vector2 = CaveFrame.opening(tight, passage)
	return [_finding("frame", tight.at.origin, false, "%s: %s only %.1f m wide and %.1f m high to go through at %.0f m along, under %.1f and %.1f m (a smaller Frame Inset, or a wider or higher passage)" % [
			_label(rock, passage), "a frame is" if count == 1 else "%d frames are too tight, one" % count, open.x, open.y, tight.off, FRAME_OPEN.x, FRAME_OPEN.y])]


static func _stretch(label: String, kind: String, span: Vector2, worst: float, at: Vector3, floor_needed: float) -> Dictionary:
	var along: String = "%.0f to %.0f m along" % [span.x, span.y] if span.y - span.x >= 1.0 else "%.0f m along" % span.x
	var text: String
	match kind:
		"slope":
			text = "%s, %s: up to %.0f degrees, steeper than %.0f (the noise makes parts of it steeper than a creature walks)" % [
					label, along, rad_to_deg(atan(worst)), MAX_SLOPE_DEGREES]
		"narrow":
			text = "%s, %s: %.1f m of walkable floor, under the %.1f m a %.1f m wide passage with a flat floor gives (wider, or a flatter floor)" % [
					label, along, worst, floor_needed, MIN_WIDTH]
		_:
			text = "%s, %s: %.1f m high, lower than %.1f m (CaveLayout.MIN_CLEAR)" % [label, along, worst, CaveLayout.MIN_CLEAR]
	return _finding(kind, at, false, text)


## Rise over run from a to b (INF straight up or down).
static func _slope(a: Vector3, b: Vector3) -> float:
	var run: float = Vector2(b.x - a.x, b.z - a.z).length()
	return absf(b.y - a.y) / run if run > 1e-3 else INF


## How wide a passage's floor is where it is flat enough to walk (shape as
## CavePassage.shape_at gives it): the flat cut, or the middle of a round bottom where it
## is no steeper than CaveLayout.MAX_SLOPE, whichever is wider.
static func walkable_floor(shape: Vector4) -> float:
	var cut: PackedFloat32Array = CavePassage.section(shape)
	var a: float = cut[1]
	var b: float = cut[3]
	var flat: float = clampf(1.0 - (cut[0] / b) * (cut[0] / b), 0.0, 1.0)
	# Where the ellipse's bottom is as steep as MAX_SLOPE: u / sqrt(1 - u^2) = slope a / b.
	var s: float = CaveLayout.MAX_SLOPE * a / b
	return 2.0 * a * maxf(sqrt(flat), s / sqrt(1.0 + s * s))


## Passage ends: open ones under the grass (ports, near misses) and joined ones off the
## floor they join.
static func _ends(rock: CaveRock) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	var open: Dictionary[String, bool] = {}
	for port: Dictionary in rock.ports():  # prepares the passages
		open["%s/%d" % [port["passage"], port["end"]]] = true
	var all_passages: Array[CavePassage] = CaveMap.passages(rock)
	var paints: Array[Node] = CaveMap.shapes_of(rock, "CavePaint")
	var rooms: Array[CaveRoom] = CaveMap.rooms(rock)  # prepared
	for passage: CavePassage in all_passages:
		var to_rock: Transform3D = CaveMap.to_rock(passage, rock)
		var last: int = passage.curve.point_count - 1
		var steps: Array[Dictionary] = []
		var is_bed: bool = _is_a_bed(rock, passage)
		for end: int in [0, last]:
			var which: int = 0 if end == 0 else 1
			var at: Vector3 = to_rock * passage.curve.get_point_position(end)
			var name_end: String = "%s, %s end" % [_label(rock, passage), "first" if which == 0 else "last"]
			if at.y >= CaveMap.GRASS:
				continue  # a way in from the grass
			if open.has("%s/%d" % [passage.name, end]):
				var miss: Array = _nearest_other(rock, passage, at, all_passages, rooms, paints)
				if not miss.is_empty() and (miss[1] as float) < NEAR_MISS:
					found.append(_finding("port", at, false, "%s at %s is open (a port), %.1f m short of %s: not joined to it" % [
							name_end, _where(at), miss[1], miss[0]]))
				else:
					found.append(_finding("port", at, true, "%s at %s is open: a port, %.1f m under the grass (fine if another cave is to join here)" % [
							name_end, _where(at), -at.y]))
				continue
			var holder: Node = null
			if passage.has_joins() and not passage.join_lost(which):
				holder = passage.joined_to(which)
			if holder == null:
				holder = CaveMap.holder_at(rock, at, passage)
			var floor_y: float = _floor_of(rock, holder, at, passage, all_passages)
			if is_nan(floor_y):
				continue
			var off: float = at.y - floor_y
			if passage.ends_as_shaft(which):
				continue  # out of a roof, or down through a floor (_shafts)
			if holder is CaveRoom and passage.bridge == CavePassage.Bridge.OFF:  # a bridge brings its own rock
				var way_in: Array = _at_the_wall(passage, to_rock, which, holder)
				if not way_in.is_empty() and way_in[1] > WALL_STEP and way_in[1] > off + 0.1:
					steps.append(_finding("step", way_in[0], false, "%s is %.1f m above the floor of %s where it comes through its wall at %s: a step there (bring it down to the floor before the wall)" % [
							name_end, way_in[1], _label(rock, holder), _where(way_in[0])]))
			# Inside a room an end over the floor is no drop: the room is open down to its floor right
			# from the wall, where the passage came in level (a bowl, or a floor that sinks).
			var over_it: bool = off > 0.0 and holder is CaveRoom and passage.bridge == CavePassage.Bridge.OFF \
					and _comes_in_level(passage, to_rock, which, holder)
			if absf(off) > STEP and not over_it:
				var holder_label: String = _label(rock, holder) if holder != null else "the passage it meets"
				steps.append(_finding("step", at, false, "%s is %.1f m %s the floor of %s: %s (an end within %.1f m of the floor is walked)" % [
						name_end, absf(off), "above" if off > 0.0 else "below", holder_label,
						"a drop out of the passage" if off > 0.0 else "a step up out of the passage", STEP]))
		found.append_array(_as_a_bed(steps) if is_bed else steps)
	return found


## Where a passage whose end (0 the first, 1 the last) is in a room comes through its wall: [the
## place on its floor line, how far that is above the room's floor there], or [] if the end is not
## in it. The room carves its own floor flat up to the wall, so a passage still coming down inside
## it leaves a step at the wall however well its end meets the floor. The room must be prepared.
static func _at_the_wall(passage: CavePassage, to_rock: Transform3D, which: int, room: CaveRoom) -> Array:
	var length: float = passage.curve.get_baked_length()
	var found: Array = []
	for k: int in ceili(length / SAMPLE):
		var along: float = k * SAMPLE
		var at: Vector3 = to_rock * passage.curve.sample_baked(along if which == 0 else length - along, true)
		var under: float = room.floor_under(at)
		if is_nan(under):
			break
		found = [at, at.y - under]
	return found


## Does a passage end in a room come through its wall on the room's floor, some way before its end?
static func _comes_in_level(passage: CavePassage, to_rock: Transform3D, which: int, room: CaveRoom) -> bool:
	var way_in: Array = _at_the_wall(passage, to_rock, which, room)
	return not way_in.is_empty() and absf(way_in[1]) <= STEP


## The floor's height (the rock's space) under a passage end in the shape it joins: a
## room's floor, the painted span's floor, or another passage's floor line where it is
## nearest (for an end meeting another passage's end, holder null). NAN if none.
static func _floor_of(rock: CaveRock, holder: Node, at: Vector3, own: CavePassage, all_passages: Array[CavePassage]) -> float:
	if holder is CaveRoom:
		var under: float = (holder as CaveRoom).floor_under(at)
		return under if not is_nan(under) else CaveMap.to_rock(holder, rock).origin.y
	if holder is CavePaint:
		var paint := holder as CavePaint
		var offset: Vector3 = CaveMap.to_rock(paint, rock).origin
		var local: Vector3 = at - offset
		var cell := Vector2i(floori(local.x / paint.block), floori(local.z / paint.block))
		for run: Vector2 in CavePaint.air_runs(paint.columns.get(cell, PackedVector3Array())):
			if local.y >= run.x - 1.0 and local.y <= run.y:
				return run.x + offset.y
		return NAN
	var others: Array[CavePassage] = []
	if holder is CavePassage:
		others.append(holder)
	else:
		for other: CavePassage in all_passages:
			if other != own and other.distance(at + Vector3.UP, 0.0) < 0.0:
				others.append(other)
	for other: CavePassage in others:
		var to_other: Transform3D = CaveMap.to_rock(other, rock)
		var local: Vector3 = to_other.affine_inverse() * at
		var offset: float = other.curve.get_closest_offset(local)
		return (to_other * other.curve.sample_baked(offset, true)).y
	return NAN


## The nearest shape to an open end other than its own passage: [label, distance] from
## a point a metre over the end to the shape's air (without noise), or []. Rooms and
## passages must be prepared.
static func _nearest_other(rock: CaveRock, own: CavePassage, at: Vector3, all_passages: Array[CavePassage],
		rooms: Array[CaveRoom], paints: Array[Node]) -> Array:
	var best: Array = []
	var probe: Vector3 = at + Vector3.UP
	var candidates: Array[Node3D] = []
	candidates.append_array(rooms)
	for paint: Node in paints:
		var box: AABB = _paint_box(rock, paint as CavePaint).grow(NEAR_MISS)
		if box.has_point(probe):
			_ready_paint(rock, paint as CavePaint)
			candidates.append(paint as Node3D)
	for other: CavePassage in all_passages:
		if other != own:
			candidates.append(other)
	for shape: Node3D in candidates:
		var d: float = shape.call("distance", probe, 0.0)
		if best.is_empty() or d < best[1]:
			best = [_label(rock, shape), maxf(d, 0.0)]
	return best


## The two shapes nearest a point (or the grass, if it is nearer): their labels.
static func _nearest_two(rock: CaveRock, shapes: Array, at: Vector3) -> PackedStringArray:
	var scored: Array[Array] = [[absf(at.y), "the grass"]]
	for entry: Array in shapes:
		var shape: Object = entry[0]
		if shape.get("fill") == true:
			continue
		var label: String = _label(rock, shape as Node) if shape is Node else "a shape"
		scored.append([absf(shape.call("distance", at, 0.0)), label])
	scored.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var names := PackedStringArray()
	for entry: Array in scored:
		if not names.has(entry[1]):
			names.append(entry[1])
		if names.size() == 2:
			break
	return names


## A shape's name for a message: its class and its path from the rock (a cave placed
## inside, then the shape).
static func _label(rock: CaveRock, node: Node) -> String:
	var parts := PackedStringArray()
	var walk: Node = node
	while walk != null and walk != rock:
		parts.insert(0, String(walk.name))
		walk = walk.get_parent()
	var kind: String = "Room" if node is CaveRoom else "Passage" if node is CavePassage \
			else "Paint" if node is CavePaint else node.get_class()
	return "%s %s" % [kind, "/".join(parts)]


static func _where(at: Vector3) -> String:
	return "(%.0f, %.0f, %.0f)" % [at.x, at.y, at.z]


static func _finding(kind: String, at: Vector3, note: bool, text: String) -> Dictionary:
	return {"kind": kind, "position": at, "note": note, "text": text}
