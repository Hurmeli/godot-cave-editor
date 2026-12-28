class_name CaveLayoutViews
extends RefCounted
## Pictures of a drawn cave's shapes, straight from the rooms, passages and paint groups,
## without sampling the rock: under a second, so a layout can be looked at before every
## bake. addons/cave_editor/caves/view_layout.gd makes them from the command
## line. CaveViews draws the sampled rock instead, slower and closer to the bake.
##
##   plan.png      seen from above, north (-z) up, +x right, a faint line every 10 m
##                 (labelled at the top and left). Floors coloured by height (the ramp of
##                 CaveViews, deepest blue): painted columns by their highest floor, rooms
##                 by their floor, outlined yellow; passages as their footprint, their floor
##                 line white where it walks, yellow steeper than CaveLayout.MAX_SLOPE and
##                 red steeper than CaveLayoutCheck.MAX_SLOPE_DEGREES, magenta ticks at the
##                 sides where the floor is too narrow; dotted light blue rings where one
##                 is a shaft. Each shape has a number (legend.txt)
##                 and the height of its floor; passage ends show theirs. Green rings are
##                 ports, white rings ends at the grass, red rings with numbers the layout
##                 check's findings.
##   profiles.png  each passage unrolled, one row each, with no vertical stretch, so its
##                 slopes are true: the grass line green, the air from floor to roof light,
##                 the floor coloured by slope as on the plan, a metre scale every 5 m, and
##                 at each end the floor of what it joins (orange) where that is a room,
##                 painted air or a passage.
##   legend.txt    the numbers, each shape's sizes, and the findings.

## Pixels per metre: the plan's longer side about SIZE pixels (2 to 16 a metre); the
## profiles PROFILE_PX.
const SIZE: int = 1400
const PROFILE_PX: int = 8
## Room round the shapes in the plan, in metres.
const MARGIN: float = 6.0
## Height of a profile row above the grass and below the deepest floor, in metres.
const PROFILE_ABOVE: float = 3.0
const PROFILE_BELOW: float = 2.0
const ROCK := Color(0.17, 0.17, 0.18)
const GRID := Color(0.27, 0.27, 0.29)
const OUTLINE := Color(1.0, 0.85, 0.2)
const AIR := Color(0.93, 0.9, 0.84)
const GRASS := Color(0.47, 0.6, 0.4)
const WALKS := Color(1, 1, 1)
const STEEP := Color(1.0, 0.85, 0.1)
const TOO_STEEP := Color(0.95, 0.1, 0.1)
const NARROW := Color(0.95, 0.2, 0.9)
const PORT := Color(0.2, 1.0, 0.4)
const SHAFT := Color(0.3, 0.8, 1.0)
const JOINED := Color(1.0, 0.55, 0.1)

## The plan's scale and corner for the cave being drawn.
static var _px: float = 4.0
static var _corner := Vector2.ZERO


## Draws the pictures into out_dir (made if missing), with the findings given (a layout
## check's; numbered in the order given). Returns {files, legend (the lines), seconds}.
static func draw(rock: CaveRock, out_dir: String, found: Array[Dictionary]) -> Dictionary:
	var started: int = Time.get_ticks_msec()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_dir))
	var passages: Array[CavePassage] = CaveMap.passages(rock, true)
	var rooms: Array[CaveRoom] = CaveMap.rooms(rock)  # prepared
	var paints: Array[CavePaint] = []
	paints.assign(CaveMap.shapes_of(rock, "CavePaint"))
	var legend := PackedStringArray()
	var numbers: Dictionary[Node, int] = {}
	for node: Node in rooms + paints + passages:
		numbers[node] = numbers.size() + 1
	var lowest: float = INF
	var highest: float = -INF
	for y: float in _floor_heights(rock, rooms, paints, passages):
		lowest = minf(lowest, y)
		highest = maxf(highest, y)
	var files: PackedStringArray = []
	var plan: Image = _plan(rock, rooms, paints, passages, numbers, found, lowest, highest)
	files.append(_save(plan, out_dir, "plan"))
	if not passages.is_empty():
		files.append(_save(_profiles(rock, passages, numbers), out_dir, "profiles"))
	legend.append("Shapes (numbers on plan.png and profiles.png), heights in metres, the grass at 0:")
	for node: Node in numbers:
		legend.append("  %d  %s" % [numbers[node], _describe(rock, node)])
	legend.append("Findings (red rings on plan.png):" if not found.is_empty() else "No findings.")
	for n: int in found.size():
		legend.append("  %d  %s%s" % [n + 1, "note: " if found[n]["note"] else "", found[n]["text"]])
	var file := FileAccess.open("%s/legend.txt" % out_dir, FileAccess.WRITE)
	file.store_string("\n".join(legend) + "\n")
	file.close()
	files.append("%s/legend.txt" % out_dir)
	return {"files": files, "legend": legend, "seconds": (Time.get_ticks_msec() - started) / 1000.0}


static func _floor_heights(rock: CaveRock, rooms: Array[CaveRoom], paints: Array[CavePaint],
		passages: Array[CavePassage]) -> PackedFloat32Array:
	var heights := PackedFloat32Array()
	for room: CaveRoom in rooms:
		heights.append(room.middle().y)
		if room.is_shaped():
			var level: float = CaveMap.to_rock(room, rock).origin.y
			for n: int in room.curve.point_count:
				heights.append(level + room.point_value(n, 0))
	for paint: CavePaint in paints:
		var offset: float = CaveMap.to_rock(paint, rock).origin.y
		for cell: Vector2i in paint.columns:
			for run: Vector2 in CavePaint.air_runs(paint.columns[cell]):
				heights.append(run.x + offset)
	for passage: CavePassage in passages:
		var to_rock: Transform3D = CaveMap.to_rock(passage, rock)
		for n: int in passage.curve.point_count:
			heights.append((to_rock * passage.curve.get_point_position(n)).y)
	if heights.is_empty():
		heights.append(0.0)
	return heights


## The plan (see the top).
static func _plan(rock: CaveRock, rooms: Array[CaveRoom], paints: Array[CavePaint], passages: Array[CavePassage],
		numbers: Dictionary[Node, int], found: Array[Dictionary], lowest: float, highest: float) -> Image:
	# The box of every shape seen from above.
	var box := Rect2()
	var first: bool = true
	var outlines: Dictionary[CaveRoom, PackedVector2Array] = {}
	for room: CaveRoom in rooms:
		var to_rock: Transform3D = CaveMap.to_rock(room, rock)
		var flat := PackedVector2Array()
		for q: Vector2 in room.outline():
			var at: Vector3 = to_rock * Vector3(q.x, 0.0, q.y)
			flat.append(Vector2(at.x, at.z))
		outlines[room] = flat
		for q: Vector2 in flat:
			box = Rect2(q, Vector2.ZERO) if first else box.expand(q)
			first = false
	for paint: CavePaint in paints:
		var painted: AABB = paint.painted_box()
		if painted.size == Vector3.ZERO:
			continue
		painted.position += CaveMap.to_rock(paint, rock).origin
		for q: Vector2 in [Vector2(painted.position.x, painted.position.z), Vector2(painted.end.x, painted.end.z)]:
			box = Rect2(q, Vector2.ZERO) if first else box.expand(q)
			first = false
	for passage: CavePassage in passages:
		var to_rock: Transform3D = CaveMap.to_rock(passage, rock)
		var length: float = passage.curve.get_baked_length()
		for k: int in ceili(length) + 1:
			var at: Vector3 = to_rock * passage.curve.sample_baked(minf(k, length), true)
			var half: float = passage.size_at(minf(k, length)).x * 0.5
			for q: Vector2 in [Vector2(at.x - half, at.z - half), Vector2(at.x + half, at.z + half)]:
				box = Rect2(q, Vector2.ZERO) if first else box.expand(q)
				first = false
	box = box.grow(MARGIN)
	_px = clampf(SIZE / maxf(box.size.x, box.size.y), 2.0, 16.0)
	_corner = box.position
	var image := Image.create(ceili(box.size.x * _px), ceili(box.size.y * _px), false, Image.FORMAT_RGB8)
	image.fill(ROCK)
	_grid(image, box)

	for paint: CavePaint in paints:
		var offset: Vector3 = CaveMap.to_rock(paint, rock).origin
		for cell: Vector2i in paint.columns:
			var runs: PackedVector2Array = CavePaint.air_runs(paint.columns[cell])
			if runs.is_empty():
				continue
			var top: Vector2 = runs[runs.size() - 1]
			var corner: Vector2i = _to_plan(Vector3(cell.x * paint.block + offset.x, 0.0, cell.y * paint.block + offset.z))
			var span := Vector2i(ceili(paint.block * _px), ceili(paint.block * _px))
			image.fill_rect(Rect2i(corner, span), CaveViews._ramp(top.x + offset.y, lowest, highest))
			if runs.size() > 1:  # more than one floor here: dotted
				CaveViews._put(image, corner + span / 2, WALKS)
	for room: CaveRoom in rooms:
		var level: float = room.middle().y
		if room.is_shaped():
			_fill_polygon(image, outlines[room], Color.BLACK, func(q: Vector2) -> Color:
				var under: float = room.floor_under(Vector3(q.x, level, q.y))
				return CaveViews._ramp(level if is_nan(under) else under, lowest, highest))
		else:
			_fill_polygon(image, outlines[room], CaveViews._ramp(level, lowest, highest))
		var flat: PackedVector2Array = outlines[room]
		for n: int in flat.size():
			CaveViews._line(image, _to_plan_2d(flat[n]), _to_plan_2d(flat[(n + 1) % flat.size()]), OUTLINE)
	for pillar: CavePillar in CaveMap.pillars(rock):  # rock, as wide as at one's chest
		var ring: PackedVector2Array = pillar.ring_at(pillar.floor_and_roof().x + 1.2, 32)
		_fill_polygon(image, ring, ROCK)
		for n: int in ring.size():
			CaveViews._line(image, _to_plan_2d(ring[n]), _to_plan_2d(ring[(n + 1) % ring.size()]), OUTLINE)
	for passage: CavePassage in passages:
		_draw_passage(image, rock, passage, lowest, highest)

	# Labels: number and floor height.
	for room: CaveRoom in rooms:
		var middle: Vector3 = room.middle()
		CaveViews._label(image, _to_plan(middle) - Vector2i(8, 12), "%d" % numbers[room], true, 3)
		CaveViews._label(image, _to_plan(middle) + Vector2i(-8, 8), CaveViews._height_name(middle.y), true)
	for paint: CavePaint in paints:
		var painted: AABB = paint.painted_box()
		if painted.size == Vector3.ZERO:
			continue
		var offset: Vector3 = CaveMap.to_rock(paint, rock).origin
		CaveViews._label(image, _to_plan(painted.get_center() + offset) - Vector2i(8, 12), "%d" % numbers[paint], true, 3)
	for passage: CavePassage in passages:
		var to_rock: Transform3D = CaveMap.to_rock(passage, rock)
		var length: float = passage.curve.get_baked_length()
		var middle: Vector3 = to_rock * passage.curve.sample_baked(length * 0.5, true)
		CaveViews._label(image, _to_plan(middle) - Vector2i(8, 12), "%d" % numbers[passage], true, 3)
		for offset: float in [0.0, length]:
			var end: Vector3 = to_rock * passage.curve.sample_baked(offset, true)
			CaveViews._label(image, _to_plan(end) + Vector2i(6, -4), CaveViews._height_name(end.y), true)
			if end.y >= CaveMap.GRASS:
				CaveViews._ring(image, _to_plan(end), 8, WALKS)
	for port: Dictionary in rock.ports():
		CaveViews._ring(image, _to_plan(port["position"]), 9, PORT)
		CaveViews._ring(image, _to_plan(port["position"]), 11, PORT)
	for n: int in found.size():
		var at: Vector2i = _to_plan(found[n]["position"])
		CaveViews._ring(image, at, 14, TOO_STEEP)
		CaveViews._label(image, at + Vector2i(12, 10), "%d" % (n + 1), true)
	return image


## A passage on the plan: its footprint coloured by floor height, its floor line by
## slope, ticks where its floor is too narrow; where it is a shaft, dotted rings instead.
static func _draw_passage(image: Image, rock: CaveRock, passage: CavePassage, lowest: float, highest: float) -> void:
	var to_rock: Transform3D = CaveMap.to_rock(passage, rock)
	var length: float = passage.curve.get_baked_length()
	var step: float = 0.5 / _px  # half a pixel: the lines across leave no gaps
	var count: int = maxi(1, ceili(length / step))
	var floor_needed: float = CaveLayoutCheck.walkable_floor(Vector4(CaveLayoutCheck.MIN_WIDTH, 3.0, 0.0, 1.0))
	var line: Array = []  # [pixel, colour] of the floor line, drawn over the footprint
	for span: Vector2 in passage.shaft_spans():
		for offset: float in [span.x, (span.x + span.y) * 0.5, span.y]:
			var ring: PackedVector3Array = passage._ring(offset)
			for n: int in range(0, ring.size(), 2):
				CaveViews._line(image, _to_plan(to_rock * ring[n]), _to_plan(to_rock * ring[(n + 1) % ring.size()]), SHAFT)
	for k: int in count + 1:
		var offset: float = length * k / count
		if passage.is_shaft_at(offset):
			continue
		var at: Vector3 = to_rock * passage.curve.sample_baked(offset, true)
		var ahead: Vector3 = to_rock * passage.curve.sample_baked(minf(offset + 0.5, length), true) \
				- to_rock * passage.curve.sample_baked(maxf(offset - 0.5, 0.0), true)
		var side := Vector3(-ahead.z, 0.0, ahead.x).normalized()
		var shape: Vector4 = passage.shape_at(offset)
		var a: Vector2i = _to_plan(at - side * shape.x * 0.5)
		var b: Vector2i = _to_plan(at + side * shape.x * 0.5)
		CaveViews._line(image, a, b, CaveViews._ramp(at.y, lowest, highest))
		line.append([_to_plan(at), _slope_color(_slope_at(passage, to_rock, offset))])
		if CaveLayoutCheck.walkable_floor(shape) < floor_needed - 0.05:
			line.append([a, NARROW])
			line.append([b, NARROW])
	for n: int in line.size():
		var pixel: Vector2i = line[n][0]
		for dx: int in [-1, 0, 1]:
			for dy: int in [-1, 0, 1]:
				CaveViews._put(image, pixel + Vector2i(dx, dy), line[n][1])


## Each passage unrolled (see the top).
static func _profiles(rock: CaveRock, passages: Array[CavePassage], numbers: Dictionary[Node, int]) -> Image:
	var longest: float = 0.0
	var rows: Array[Vector2] = []  # per passage: the highest and lowest height drawn
	for passage: CavePassage in passages:
		longest = maxf(longest, passage.curve.get_baked_length())
		var to_rock: Transform3D = CaveMap.to_rock(passage, rock)
		var low: float = 0.0
		var length: float = passage.curve.get_baked_length()
		for k: int in ceili(length) + 1:
			low = minf(low, (to_rock * passage.curve.sample_baked(minf(k, length), true)).y)
		rows.append(Vector2(PROFILE_ABOVE, low - PROFILE_BELOW))
	var left: int = 40
	var width: int = left + ceili((longest + 8.0) * PROFILE_PX)
	var height: int = 0
	for row: Vector2 in rows:
		height += ceili((row.x - row.y) * PROFILE_PX) + 20
	var image := Image.create(width, height, false, Image.FORMAT_RGB8)
	image.fill(ROCK)
	var top: int = 0
	for n: int in passages.size():
		var passage: CavePassage = passages[n]
		var to_rock: Transform3D = CaveMap.to_rock(passage, rock)
		var length: float = passage.curve.get_baked_length()
		var row: Vector2 = rows[n]
		var row_height: int = ceili((row.x - row.y) * PROFILE_PX)
		var y_of := func(y: float) -> int: return top + 18 + roundi((row.x - y) * PROFILE_PX)
		CaveViews._label(image, Vector2i(4, top + 4), "%d" % numbers[passage], true)
		# The metre scale and the grass.
		for metre: int in range(0, ceili(length) + 1, 5):
			var x: int = left + metre * PROFILE_PX
			for y: int in range(top + 18, top + 18 + row_height):
				if y % 3 == 0:
					CaveViews._put(image, Vector2i(x, y), GRID)
			if metre % 10 == 0:
				CaveViews._label(image, Vector2i(x + 2, top + 4), "%d" % metre, false, 1)
		image.fill_rect(Rect2i(left, y_of.call(0.0), width - left, 2), GRASS)
		var count: int = maxi(1, ceili(length * PROFILE_PX))
		for k: int in count + 1:
			var offset: float = length * k / count
			var at: Vector3 = to_rock * passage.curve.sample_baked(offset, true)
			var x: int = left + roundi(offset * PROFILE_PX)
			var roof: float = at.y + passage.shape_at(offset).y
			for y: int in range(y_of.call(roof), y_of.call(at.y)):
				CaveViews._put(image, Vector2i(x, y), AIR)
			var color: Color = SHAFT if passage.is_shaft_at(offset) else _slope_color(_slope_at(passage, to_rock, offset))
			for dy: int in [0, 1, 2]:
				CaveViews._put(image, Vector2i(x, y_of.call(at.y) + dy), color)
		# The floor of what each end joins.
		for end: int in [0, passage.curve.point_count - 1]:
			var which: int = 0 if end == 0 else 1
			var at: Vector3 = to_rock * passage.curve.get_point_position(end)
			var holder: Node = passage.joined_to(which) if passage.has_joins() and not passage.join_lost(which) else null
			if holder == null:
				holder = CaveMap.holder_at(rock, at, passage)
			var floor_y: float = CaveLayoutCheck._floor_of(rock, holder, at, passage, passages)
			var x: int = left + (0 if which == 0 else roundi(length * PROFILE_PX))
			if not is_nan(floor_y):
				var direction: int = -1 if which == 0 else 1
				for dx: int in range(0, 4 * PROFILE_PX):
					for dy: int in [0, 1, 2]:
						CaveViews._put(image, Vector2i(x + dx * direction, y_of.call(floor_y) + dy), JOINED)
			CaveViews._label(image, Vector2i(x + (4 if which == 1 else -36), y_of.call(at.y) + 6), CaveViews._height_name(at.y), true, 1)
		top += row_height + 20
	return image


## The floor's slope in degrees a distance along a passage, over the metre round it.
static func _slope_at(passage: CavePassage, to_rock: Transform3D, offset: float) -> float:
	var length: float = passage.curve.get_baked_length()
	var a: Vector3 = to_rock * passage.curve.sample_baked(maxf(offset - 0.5, 0.0), true)
	var b: Vector3 = to_rock * passage.curve.sample_baked(minf(offset + 0.5, length), true)
	return rad_to_deg(atan(CaveLayoutCheck._slope(a, b)))


static func _slope_color(degrees: float) -> Color:
	if degrees > CaveLayoutCheck.MAX_SLOPE_DEGREES:
		return TOO_STEEP
	return STEEP if degrees > rad_to_deg(atan(CaveLayout.MAX_SLOPE)) else WALKS


## What a room's points have of their own, from the least to the greatest round the outline.
static func _describe_points(room: CaveRoom) -> String:
	var text: String = ""
	for k: int in CaveRoom.LISTS.size():
		var least: float = INF
		var greatest: float = -INF
		for n: int in room.curve.point_count:
			least = minf(least, room.point_value(n, k))
			greatest = maxf(greatest, room.point_value(n, k))
		if not (room.get(CaveRoom.LISTS[k]) as PackedFloat32Array).is_empty() or (k >= 2 and greatest != 0.0) or (k >= 2 and least != 0.0):
			text += ", %s %s" % [CaveRoom.FIELDS[k].replace("_", " "),
					"%.1f" % least if is_equal_approx(least, greatest) else "%.1f to %.1f" % [least, greatest]]
	if room.unevenness > 0.0:
		text += ", uneven %.1f m (bays %.0f m, seed %d)" % [room.unevenness, room.bay_size, room.outline_seed]
	if room.floor_middle != 0.0:
		text += ", %s %.1f m" % ["a mound" if room.floor_middle > 0.0 else "a bowl", absf(room.floor_middle)]
	if room.floor_swells > 0.0:
		text += ", swells %.1f m (%.0f m wide, seed %d)" % [room.floor_swells, room.swell_size, room.floor_seed]
	for channel: CaveChannel in room.channels():
		text += ", %s %.1f m wide, %.1f m deep" % [channel.name, channel.width, channel.depth]
	return text


static func _describe_pillars(rock: CaveRock, room: CaveRoom) -> String:
	var sizes := PackedStringArray()
	for pillar: CavePillar in CaveMap.pillars(rock):
		if room in pillar.holders():
			var span: Vector2 = pillar.floor_and_roof()
			sizes.append("%s %.1f x %.1f m, %.1f m high" % [pillar.name, pillar.width, pillar.length, span.y - span.x])
	return "" if sizes.is_empty() else "; standing in it: %s" % ", ".join(sizes)


static func _describe_roof(room: CaveRoom) -> String:
	match room.roof:
		CaveRoom.Roof.DOMED:
			return "domed, walls %.1f" % room.wall_height
		CaveRoom.Roof.PEAKED:
			return "peaked %.1f, %.1f m off its middle, walls %.1f" % [room.top_x, room.top_z, room.wall_height]
		CaveRoom.Roof.RIDGED:
			return "a ridge turned %.0f degrees, winding %.1f m, walls %.1f" % [room.ridge_turn, room.ridge_winding, room.wall_height]
	return "flat roof"


static func _describe(rock: CaveRock, node: Node) -> String:
	var label: String = CaveLayoutCheck._label(rock, node)
	if node is CaveRoom:
		var room := node as CaveRoom
		var size: Vector2 = room.curve_box().size
		return "%s: floor %.1f, %.1f m high (%s), about %.0f x %.0f m%s" % [label, room.middle().y, room.clear_height(),
				_describe_roof(room), size.x, size.y,
				_describe_points(room) + _describe_pillars(rock, room)]
	if node is CavePaint:
		var paint := node as CavePaint
		var painted: AABB = paint.painted_box()
		painted.position += CaveMap.to_rock(paint, rock).origin
		return "%s: %d columns, floors %.1f to roofs %.1f, rounding %.1f" % [label, paint.columns.size(),
				painted.position.y, painted.end.y, paint.rounding]
	var passage := node as CavePassage
	var to_rock: Transform3D = CaveMap.to_rock(passage, rock)
	var length: float = passage.curve.get_baked_length()
	var start: Vector3 = to_rock * passage.curve.sample_baked(0.0, true)
	var end: Vector3 = to_rock * passage.curve.sample_baked(length, true)
	var steepest: float = 0.0
	var narrowest: float = INF
	var lowest_roof: float = INF
	var previous: Vector3 = start
	for k: int in range(1, ceili(length) + 1):
		var at: Vector3 = to_rock * passage.curve.sample_baked(minf(k, length), true)
		if passage.is_shaft_at(minf(k, length)):
			previous = at
			continue
		steepest = maxf(steepest, rad_to_deg(atan(CaveLayoutCheck._slope(previous, at))))
		previous = at
	for k: int in ceili(length) + 1:
		var shape: Vector4 = passage.shape_at(minf(k, length))
		narrowest = minf(narrowest, shape.x)
		lowest_roof = minf(lowest_roof, shape.y)
	var shafts := PackedStringArray()
	for span: Vector2 in passage.shaft_spans():
		var down: float = (to_rock * passage.curve.sample_baked(span.x, true)).y
		var up: float = (to_rock * passage.curve.sample_baked(span.y, true)).y
		shafts.append("; a shaft %s %.1f m to %.1f%s" % ["up" if up > down else "down", absf(up - down), up,
				" (open)" if maxf(up, down) > 0.0 else ""])
	return "%s: %.0f m long, floor %.1f to %.1f, steepest %.0f degrees, %.1f m wide at its narrowest, %.1f m high at its lowest%s" % [
			label, length, start.y, end.y, steepest, narrowest, lowest_roof, "".join(shafts)]


## A faint line every 10 m, labelled.
static func _grid(image: Image, box: Rect2) -> void:
	for x: int in range(ceili(box.position.x / 10.0) * 10, floori(box.end.x) + 1, 10):
		var px: int = _to_plan_2d(Vector2(x, 0)).x
		for y: int in image.get_height():
			CaveViews._put(image, Vector2i(px, y), GRID)
		CaveViews._label(image, Vector2i(px + 3, 3), "%d" % x, true, 1)
	for z: int in range(ceili(box.position.y / 10.0) * 10, floori(box.end.y) + 1, 10):
		var py: int = _to_plan_2d(Vector2(0, z)).y
		for x: int in image.get_width():
			CaveViews._put(image, Vector2i(x, py), GRID)
		CaveViews._label(image, Vector2i(3, py + 3), "%d" % z, true, 1)


## In one colour, or the one `color_at` gives for a place (x, z).
static func _fill_polygon(image: Image, polygon: PackedVector2Array, color: Color, color_at: Callable = Callable()) -> void:
	var low: Vector2 = polygon[0]
	var high: Vector2 = polygon[0]
	for q: Vector2 in polygon:
		low = low.min(q)
		high = high.max(q)
	var from: Vector2i = _to_plan_2d(low)
	var to: Vector2i = _to_plan_2d(high)
	for y: int in range(from.y, to.y + 1):
		for x: int in range(from.x, to.x + 1):
			var q: Vector2 = _corner + Vector2(x + 0.5, y + 0.5) / _px
			if Geometry2D.is_point_in_polygon(q, polygon):
				CaveViews._put(image, Vector2i(x, y), color_at.call(q) if color_at.is_valid() else color)


static func _to_plan(p: Vector3) -> Vector2i:
	return _to_plan_2d(Vector2(p.x, p.z))


static func _to_plan_2d(q: Vector2) -> Vector2i:
	return Vector2i(((q - _corner) * _px).round())


static func _save(image: Image, folder: String, file: String) -> String:
	var path: String = "%s/%s.png" % [folder, file]
	image.save_png(path)
	return path
