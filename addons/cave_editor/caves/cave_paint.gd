@tool
class_name CavePaint
extends Node3D
## Air painted into a CaveRock by hand: the cave's overall shape,
## drawn with the cave editor (addons/cave_editor/) in the 3D view, with detail added by
## make_detail(). Put it under a CaveRock like any other shape; only its position counts
## (not rotation or scale). A cave can have several (groups): each is moved as one with
## Godot's move tool, carrying the passage ends in its air along (as a CaveRoom does),
## and has its own rounding and roughness. Heights are in this node's own space: the
## grass is at grass().
##
## The painting is a grid of columns `block` metres square. Each column holds spans of
## air, floor to roof, heights snapped to `step`, each with a tag saying what it is for
## (Tag). To the baker it is one shape: the exact distance to the painted boxes,
## sampled on a lattice `smooth` metres apart and read between its points, which rounds
## the boxes' edges and corners off, and blurred over `rounding` metres, which rounds
## them more and turns steps into slopes; roughened by the rock's noise, less on floors.
## Columns whose floors rise `step` at a time become a ramp. Air painted above the grass
## opens the cave to the sky (an entrance, a skylight).

enum Tag { PLAIN, RUBBLE }
## Tag colours in the editor's preview.
const TAG_COLORS: Array[Color] = [Color(0.3, 0.6, 1.0, 0.3), Color(0.95, 0.55, 0.2, 0.35)]
## Floors at the editor's floor height are drawn in this.
const LEVEL_COLOR: Color = Color(1.0, 0.85, 0.2, 0.6)
const TAG_NAMES: Array[String] = ["Plain", "Rubble"]
## The distance is exact within this many metres of painted air, and this outside it.
const REACH: float = 6.0
## Noise on floors is this share of the walls'.
const FLOOR_NOISE: float = 0.25
## Air reaching this high is open to the sky (the editor's "to surface" paints up to it).
const SKY: float = 2.0
## A roof painted higher than this (and not open to the sky) leaves too little rock under
## the grass once the noise has moved it: the 2 m rule plus the roughness. The editor's
## brush turns red over it.
const HIGHEST_ROOF: float = -2.5

## Width of a column, in metres.
@export var block: float = 2.0
## Heights snap to this, in metres.
@export var step: float = 0.5
## Column (x, z index) -> its spans of air, each Vector3(floor, roof, tag), in this node's
## space, sorted by floor, not overlapping.
@export var columns: Dictionary[Vector2i, PackedVector3Array] = {}:
	set(value):
		columns = value
		_update_preview()
## Lattice spacing the shape is read from, in metres: more rounds the corners off more.
@export_range(0.5, 3.0, 0.25) var smooth: float = 1.0
## How far the painted boxes are blurred, in metres: corners and roof edges rounded and
## steps turned into slopes about this far. Over about 1.5 m, passages one column wide
## (2 m) get narrower.
@export_range(0.0, 3.0, 0.25) var rounding: float = 0.0
## How far the walls are pushed in and out by noise, in metres.
@export_range(0.0, 3.0, 0.05) var roughness: float = 0.6
## How softly this shape merges with what came before it, in metres.
@export_range(0.0, 5.0, 0.1) var blend: float = 1.0
## Picks the detail make_detail() adds.
@export var detail_seed: int = 1
## The painting's hash (and the Start markers') when make_detail() last ran (detail_stale()).
@export_storage var detail_of: int = 0

## Carves air (the baker asks every shape).
var fill: bool = false
## The floor height the editor paints at, shown as a grid, with the floors at it
## highlighted (NAN hides it).
var edit_level: float = NAN:
	set(value):
		edit_level = value
		_update_level()
		_update_faces()
## The editor's view: painted air below view_low and above view_high is not shown.
var view_low: float = -INF:
	set(value):
		if value == view_low:
			return
		view_low = value
		_update_faces()
		_update_boxes()
var view_high: float = INF:
	set(value):
		if value == view_high:
			return
		view_high = value
		_update_faces()
		_update_boxes()
## The editor's brush, a box in this node's space (empty hides it), red with warn. The
## painted blocks round it are drawn whole.
var cursor: AABB = AABB():
	set(value):
		if value == cursor:
			return
		cursor = value
		_update_cursor()
		_update_boxes()
var cursor_warn: bool = false:
	set(value):
		cursor_warn = value
		_update_cursor()

## Set by prepare(): the lattice of distances in cave space.
var _lattice_origin: Vector3
var _lattice_size: Vector3i
var _lattice := PackedFloat32Array()
var _painted_bounds: AABB
var _faces_mesh: MeshInstance3D
var _boxes_mesh: MultiMeshInstance3D
var _level_mesh: MeshInstance3D
var _cursor_mesh: MeshInstance3D
## Where the group was in its CaveRock when last seen (editor), to carry joined ends along.
var _last_place: Transform3D
var _placed: bool = false


func _ready() -> void:
	if Engine.is_editor_hint():
		_update_preview()
		set_notify_transform(true)
		_remember_place()


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSFORM_CHANGED and Engine.is_editor_hint() and is_inside_tree():
		var rock := get_parent() as CaveRock
		if rock != null and _placed:
			var now: Transform3D = CaveMap.to_rock(self, rock)
			if not now.is_equal_approx(_last_place):
				carry_ends(rock, _last_place, now)
		_remember_place()


func _remember_place() -> void:
	var rock := get_parent() as CaveRock
	_placed = rock != null
	if _placed:
		_last_place = CaveMap.to_rock(self, rock)


## Moves the ends of the rock's passages that were in this group's air with it placed at
## `before` (in the rock's space) to where it is placed at `after`. Returns how many
## ends moved.
func carry_ends(rock: CaveRock, before: Transform3D, after: Transform3D) -> int:
	return CaveMap.carry_ends(rock, func(at: Vector3) -> bool: return has_air_at(before.affine_inverse() * at),
			after * before.affine_inverse(), self)


## The grass's height in this node's space (0 unless the group was moved up or down).
func grass() -> float:
	var rock := get_parent() as CaveRock
	return -CaveMap.to_rock(self, rock).origin.y if rock != null else 0.0


## Paints air from floor to roof in a column (heights snapped to step), tagged; it
## replaces what was there between them.
func paint(cell: Vector2i, floor_y: float, roof_y: float, tag: int) -> void:
	var low: float = snappedf(floor_y, step)
	var high: float = snappedf(roof_y, step)
	if high <= low:
		return
	var spans: PackedVector3Array = cut_spans(columns.get(cell, PackedVector3Array()), low, high)
	spans.append(Vector3(low, high, tag))
	columns[cell] = merge_spans(spans)
	_update_preview()


## Puts rock back from floor to roof in a column.
func erase(cell: Vector2i, floor_y: float, roof_y: float) -> void:
	if not columns.has(cell):
		return
	var spans: PackedVector3Array = cut_spans(columns[cell], snappedf(floor_y, step), snappedf(roof_y, step))
	if spans.is_empty():
		columns.erase(cell)
	else:
		columns[cell] = spans
	_update_preview()


## The spans without what lies between low and high (pieces sticking out are kept).
static func cut_spans(spans: PackedVector3Array, low: float, high: float) -> PackedVector3Array:
	var kept := PackedVector3Array()
	for span: Vector3 in spans:
		if span.y <= low or span.x >= high:
			kept.append(span)
			continue
		if span.x < low:
			kept.append(Vector3(span.x, low, span.z))
		if span.y > high:
			kept.append(Vector3(high, span.y, span.z))
	return kept


## Sorted by floor, spans of one tag that touch made one.
static func merge_spans(spans: PackedVector3Array) -> PackedVector3Array:
	var sorted: Array[Vector3] = []
	sorted.assign(spans)
	sorted.sort_custom(func(a: Vector3, b: Vector3) -> bool: return a.x < b.x)
	var merged := PackedVector3Array()
	for span: Vector3 in sorted:
		var last: int = merged.size() - 1
		if last >= 0 and merged[last].z == span.z and merged[last].y >= span.x - 1e-4:
			merged[last].y = maxf(merged[last].y, span.y)
		else:
			merged.append(span)
	return merged


## The air of a column regardless of tags: Vector2(floor, roof) runs, sorted.
static func air_runs(spans: PackedVector3Array) -> PackedVector2Array:
	var runs := PackedVector2Array()
	for span: Vector3 in spans:  # sorted by floor
		var last: int = runs.size() - 1
		if last >= 0 and runs[last].y >= span.x - 1e-4:
			runs[last].y = maxf(runs[last].y, span.y)
		else:
			runs.append(Vector2(span.x, span.y))
	return runs


## The painted boxes' box, in this node's space (empty without paint).
func painted_box() -> AABB:
	var box := AABB()
	var first: bool = true
	for cell: Vector2i in columns:
		for span: Vector3 in columns[cell]:
			var one := AABB(Vector3(cell.x * block, span.x, cell.y * block), Vector3(block, span.y - span.x, block))
			box = one if first else box.merge(one)
			first = false
	return box


## What the lattice was last worked out for (prepare), so preparing again for the same is
## free.
var _prepared_key: int = 0


## Called by the baker before sampling: works out the lattice of distances.
func prepare(to_cave: Transform3D) -> void:
	var offset: Vector3 = to_cave.origin
	# Free if nothing it depends on changed since last time (the lattice takes up to a
	# second): the place, the painting, its spacing and rounding.
	var key: int = hash([offset, columns.hash(), block, smooth, rounding])
	if key == _prepared_key:
		return
	_prepared_key = key
	_painted_bounds = painted_box()
	_painted_bounds.position += offset
	if columns.is_empty():
		_lattice_size = Vector3i.ZERO
		_lattice.clear()
		return
	var region: AABB = _painted_bounds.grow(REACH)
	_lattice_origin = (region.position / smooth).floor() * smooth
	_lattice_size = Vector3i(((region.end - _lattice_origin) / smooth).ceil()) + Vector3i.ONE
	# The columns round the painting as a flat array of air runs in cave space, with an
	# empty ring round them.
	var reach: int = ceili(REACH / block) + 1
	var low := Vector2i(1 << 30, 1 << 30)
	var high := Vector2i(-(1 << 30), -(1 << 30))
	for cell: Vector2i in columns:
		low = low.min(cell)
		high = high.max(cell)
	low -= Vector2i(reach, reach)
	high += Vector2i(reach, reach)
	var width: int = high.x - low.x + 1
	var runs: Array[PackedVector2Array] = []
	runs.resize(width * (high.y - low.y + 1))
	for cell: Vector2i in columns:
		var air: PackedVector2Array = air_runs(columns[cell])
		for n: int in air.size():
			air[n] += Vector2(offset.y, offset.y)
		runs[(cell.x - low.x) + (cell.y - low.y) * width] = air
	var corner := Vector2(offset.x, offset.z)
	_lattice.resize(_lattice_size.x * _lattice_size.y * _lattice_size.z)
	var search: int = ceili(REACH / block)
	for k: int in _lattice_size.z:
		for i: int in _lattice_size.x:
			var q2 := Vector2(_lattice_origin.x + i * smooth, _lattice_origin.z + k * smooth)
			var own := Vector2i(((q2 - corner) / block).floor())
			for j: int in _lattice_size.y:
				var y: float = _lattice_origin.y + j * smooth
				_lattice[i + _lattice_size.x * (j + _lattice_size.y * k)] = \
						_exact(q2, y, own, search, runs, low, width, high, corner)
	_blur(rounding)


## Blurs the lattice by about `metres` ([1, 2, 1] passes along each axis, as many as make
## a spread of half that).
func _blur(metres: float) -> void:
	var sigma: float = metres * 0.5 / smooth
	var passes: int = roundi(2.0 * sigma * sigma)
	var steps: Array[int] = [1, _lattice_size.x, _lattice_size.x * _lattice_size.y]
	var counts: Array[int] = [_lattice_size.x, _lattice_size.y, _lattice_size.z]
	for pass_number: int in passes:
		for axis: int in 3:
			var stride: int = steps[axis]
			var count: int = counts[axis]
			var source := PackedFloat32Array(_lattice)
			for n: int in _lattice.size():
				var along: int = (n / stride) % count
				var before: float = source[n - stride] if along > 0 else source[n]
				var after: float = source[n + stride] if along < count - 1 else source[n]
				_lattice[n] = (before + 2.0 * source[n] + after) * 0.25


## The exact distance from a cave-space point (q2 across, y up) to the painted air's
## surface, negative inside, within REACH.
func _exact(q2: Vector2, y: float, own: Vector2i, search: int, runs: Array[PackedVector2Array],
		low: Vector2i, width: int, high: Vector2i, corner: Vector2) -> float:
	var inside: bool = false
	if own.x >= low.x and own.y >= low.y and own.x <= high.x and own.y <= high.y:
		for run: Vector2 in runs[(own.x - low.x) + (own.y - low.y) * width]:
			if y > run.x and y < run.y:
				inside = true
				break
	var best: float = REACH
	for dz: int in range(-search, search + 1):
		var cz: int = own.y + dz
		if cz < low.y or cz > high.y:
			continue
		for dx: int in range(-search, search + 1):
			var cx: int = own.x + dx
			if cx < low.x or cx > high.x:
				continue
			# Across: from the point to the column's square (0 inside it).
			var square: Vector2 = corner + Vector2(cx, cz) * block
			var gap: Vector2 = (square - q2).max(q2 - square - Vector2(block, block)).max(Vector2.ZERO)
			var across: float = gap.length()
			if across >= best:
				continue
			var air: PackedVector2Array = runs[(cx - low.x) + (cz - low.y) * width]
			var up: float = INF
			if inside:
				# To the rock: in this column, 0 unless the height is in air.
				up = 0.0
				for run: Vector2 in air:
					if y > run.x and y < run.y:
						up = minf(y - run.x, run.y - y)
						break
			else:
				for run: Vector2 in air:
					up = minf(up, maxf(maxf(run.x - y, y - run.y), 0.0))
			if up == INF:
				continue
			best = minf(best, sqrt(across * across + up * up))
	return -best if inside else best


## Cave-space box that holds the painted air.
func bounds(_to_cave: Transform3D) -> AABB:
	return _painted_bounds.grow(smooth)


## Signed distance from a cave-space point to the painted air's surface, negative
## inside, read between the lattice's points; noise (-1..1) pushes walls and roofs in
## and out by roughness, floors by FLOOR_NOISE of it.
func distance(p: Vector3, noise: float) -> float:
	if _lattice.is_empty():
		return REACH
	var g: Vector3 = (p - _lattice_origin) / smooth
	var at := Vector3i(g.floor())
	if at.x < 0 or at.y < 0 or at.z < 0 or at.x >= _lattice_size.x - 1 or at.y >= _lattice_size.y - 1 \
			or at.z >= _lattice_size.z - 1:
		return REACH
	var t: Vector3 = g - Vector3(at)
	var sx: int = _lattice_size.x
	var plane: int = sx * _lattice_size.y
	var base: int = at.x + sx * at.y + plane * at.z
	var c000: float = _lattice[base]
	var c100: float = _lattice[base + 1]
	var c010: float = _lattice[base + sx]
	var c110: float = _lattice[base + sx + 1]
	var c001: float = _lattice[base + plane]
	var c101: float = _lattice[base + plane + 1]
	var c011: float = _lattice[base + plane + sx]
	var c111: float = _lattice[base + plane + sx + 1]
	var bottom: float = lerpf(lerpf(c000, c100, t.x), lerpf(c001, c101, t.x), t.z)
	var top: float = lerpf(lerpf(c010, c110, t.x), lerpf(c011, c111, t.x), t.z)
	var d: float = lerpf(bottom, top, t.y)
	# Going up from a floor the distance falls (into the air) a metre a metre.
	var floor_share: float = clampf((bottom - top) / smooth, 0.0, 1.0)
	return d + roughness * noise * lerpf(1.0, FLOOR_NOISE, floor_share)


## Adds the detail the painting asks for under a child named Detail (replacing what was
## there): loose stones on every floor (CaveStones), more and bigger on rubble, and
## fallen blocks (CaveChamber fills) on rubble. Writes the cave's map into the CaveRock
## above it (its "cave" metadata, see map()). Returns the number of shapes added.
func make_detail() -> int:
	var old: Node = get_node_or_null("Detail")
	if old != null:
		remove_child(old)
		old.free()
	var detail := Node3D.new()
	detail.name = "Detail"
	add_child(detail)
	var keeper: Node = owner if owner != null else self
	detail.owner = keeper
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(["paint detail", detail_seed])
	var stones := CaveStones.new()
	stones.name = "Stones"
	stones.look_seed = detail_seed
	var points := PackedVector4Array()
	var blocks: int = 0
	var cells: Array[Vector2i] = []
	cells.assign(columns.keys())
	cells.sort()
	var ground: float = grass()
	for cell: Vector2i in cells:
		for span: Vector3 in columns[cell]:
			if span.x >= ground or not _is_floor(cell, span.x):
				continue
			var rubble: bool = int(span.z) == Tag.RUBBLE
			var count: int = rng.randi_range(3, 6) if rubble else rng.randi_range(0, 2)
			for n: int in count:
				var size: float = lerpf(0.3, 1.1, rng.randf() ** 1.5) if rubble else lerpf(0.15, 0.6, rng.randf() ** 2.0)
				points.append(Vector4((cell.x + rng.randf()) * block, span.x + 0.5, (cell.y + rng.randf()) * block, size))
			if rubble and rng.randf() < 0.35:
				var fallen := CaveChamber.new()
				fallen.name = "Block%d" % (blocks + 1)
				fallen.fill = true
				fallen.block = true
				fallen.size = Vector3(rng.randf_range(1.5, 3.5), rng.randf_range(1.0, 2.2), rng.randf_range(1.5, 3.5))
				fallen.corner = 0.4
				fallen.roughness = 0.3
				fallen.blend = 0.5
				fallen.position = Vector3((cell.x + 0.5) * block, span.x + fallen.size.y * 0.25, (cell.y + 0.5) * block)
				fallen.rotation = Vector3(rng.randf_range(-0.25, 0.25), rng.randf() * TAU, rng.randf_range(-0.25, 0.25))
				detail.add_child(fallen)
				fallen.owner = keeper
				blocks += 1
	stones.stones = points
	detail.add_child(stones)
	stones.owner = keeper
	var rock := get_parent() as CaveRock
	if rock != null:
		rock.set_meta(&"cave", map())
	detail_of = _detail_key()
	return blocks + 1


## Does painted air reach the grass anywhere (an entrance or a skylight)?
func has_way_in() -> bool:
	var ground: float = grass()
	for cell: Vector2i in columns:
		for run: Vector2 in air_runs(columns[cell]):
			if run.x < ground and run.y >= ground:
				return true
	return false


## Is there painted air at a point in this node's space (or a metre under its floor)?
func has_air_at(local: Vector3) -> bool:
	var cell := Vector2i(floori(local.x / block), floori(local.z / block))
	for span: Vector3 in columns.get(cell, PackedVector3Array()):
		if local.y >= span.x - 1.0 and local.y <= span.y:
			return true
	return false


## Has the painting changed since make_detail() last ran (its stones, blocks and map are
## for an older one)?
func detail_stale() -> bool:
	return detail_of != _detail_key()


func _detail_key() -> int:
	var rock := get_parent() as CaveRock
	return hash([columns.hash(), rock.starts() if rock != null else PackedVector3Array()])


## Is there rock under this floor (not more air of another span right below)?
func _is_floor(cell: Vector2i, floor_y: float) -> bool:
	for span: Vector3 in columns[cell]:
		if absf(span.y - floor_y) < 1e-4:
			return false
	return true


## The cave's map (CaveMap.build of the CaveRock above), empty out of a CaveRock.
func map() -> Dictionary:
	var rock := get_parent() as CaveRock
	return CaveMap.build(rock) if rock != null else {}


## Adds the painting's floors to a map (offset: this node's position in the rock's
## space): each column's floors under the grass, joined to the columns beside it whose
## floors are within CaveMap.CLIMB and share CaveMap.CLEAR of air.
func add_floors(map: CaveMap, offset: Vector3) -> void:
	var by_cell: Dictionary[Vector2i, Array] = {}
	var cells: Array[Vector2i] = []
	cells.assign(columns.keys())
	cells.sort()
	for cell: Vector2i in cells:
		for run: Vector2 in air_runs(columns[cell]):
			if run.x + offset.y >= 0.0:
				continue
			var is_rubble: bool = false
			for span: Vector3 in columns[cell]:
				if absf(span.x - run.x) < 1e-4:
					is_rubble = int(span.z) == Tag.RUBBLE
			var point: Vector3 = offset + Vector3((cell.x + 0.5) * block, run.x, (cell.y + 0.5) * block)
			var n: int = map.add(point, offset.y + run.y, is_rubble, false, run.y + offset.y >= 0.0)
			if not by_cell.has(cell):
				by_cell[cell] = []
			by_cell[cell].append(n)
	for cell: Vector2i in by_cell:
		for n: int in by_cell[cell]:
			var level_round: bool = true
			for side: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var level_here: bool = false
				for m: int in by_cell.get(cell + side, []):
					if absf(map.points[m].y - map.points[n].y) < 0.01:
						level_here = true
					if absf(map.points[m].y - map.points[n].y) <= CaveMap.CLIMB \
							and minf(map.roofs[m], map.roofs[n]) - maxf(map.points[m].y, map.points[n].y) >= CaveMap.CLEAR:
						map.join(n, m)
				level_round = level_round and level_here
			map.level[n] = level_round


## The faces of the painted air that meet rock (Vector3i side, from the air towards the
## rock), between low and high: [side, one corner, the opposite corner, tag]. Floors and
## roofs cut off by low or high are left out, so the view looks into the air there.
func outer_faces(low: float = -INF, high: float = INF) -> Array[Array]:
	var faces: Array[Array] = []
	var runs_of: Dictionary[Vector2i, PackedVector2Array] = {}
	for cell: Vector2i in columns:
		runs_of[cell] = air_runs(columns[cell])
	for cell: Vector2i in columns:
		var runs: PackedVector2Array = runs_of[cell]
		var x0: float = cell.x * block
		var z0: float = cell.y * block
		for span: Vector3 in columns[cell]:
			var a: float = maxf(span.x, low)
			var b: float = minf(span.y, high)
			if b <= a:
				continue
			var tag: int = int(span.z)
			if a == span.x and _run_edge(runs, a, true):
				faces.append([Vector3i.DOWN, Vector3(x0, a, z0), Vector3(x0 + block, a, z0 + block), tag])
			if b == span.y and _run_edge(runs, b, false):
				faces.append([Vector3i.UP, Vector3(x0, b, z0), Vector3(x0 + block, b, z0 + block), tag])
			for side: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var x: float = x0 + (block if side.x > 0 else 0.0)
				var z: float = z0 + (block if side.y > 0 else 0.0)
				var along := Vector3(0, 0, block) if side.x != 0 else Vector3(block, 0, 0)
				for gap: Vector2 in _gaps(a, b, runs_of.get(cell + side, PackedVector2Array())):
					faces.append([Vector3i(side.x, 0, side.y), Vector3(x, gap.x, z), Vector3(x, gap.y, z) + along, tag])
	return faces


## Does an air run start (floor) or end (roof) at y?
static func _run_edge(runs: PackedVector2Array, y: float, floor_side: bool) -> bool:
	for run: Vector2 in runs:
		if absf((run.x if floor_side else run.y) - y) < 1e-4:
			return true
	return false


## The parts of a to b not in any of the runs (sorted).
static func _gaps(a: float, b: float, runs: PackedVector2Array) -> PackedVector2Array:
	var gaps := PackedVector2Array()
	var at: float = a
	for run: Vector2 in runs:
		if run.y <= at:
			continue
		if run.x >= b:
			break
		if run.x > at:
			gaps.append(Vector2(at, run.x))
		at = maxf(at, run.y)
		if at >= b:
			break
	if at < b:
		gaps.append(Vector2(at, b))
	return gaps


## The painted block a ray (in this node's space) meets first, between low and high:
## {"cell": Vector2i, "floor": its span's floor}, or empty if it meets none.
func pick(origin: Vector3, direction: Vector3, low: float = -INF, high: float = INF) -> Dictionary:
	var best: float = INF
	var found: Dictionary = {}
	for cell: Vector2i in columns:
		for span: Vector3 in columns[cell]:
			var a: float = maxf(span.x, low)
			var b: float = minf(span.y, high)
			if b <= a:
				continue
			var box := AABB(Vector3(cell.x * block, a, cell.y * block), Vector3(block, b - a, block))
			var hit: Variant = box.intersects_ray(origin, direction)
			if hit == null:
				continue
			var t: float = ((hit as Vector3) - origin).length()
			if t < best:
				best = t
				found = {"cell": cell, "floor": span.x}
	return found


func _update_preview() -> void:
	_update_faces()
	_update_boxes()
	_update_level()


## The editor's view of the painting: its outer faces, shaded by side, the floors at the
## floor height highlighted.
func _update_faces() -> void:
	if not Engine.is_editor_hint() or not is_inside_tree():
		return
	if _faces_mesh == null:
		_faces_mesh = MeshInstance3D.new()
		_faces_mesh.name = "Faces"
		_faces_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_faces_mesh.add_to_group(&"cave_shape_previews")
		var material := CaveField.preview_material(Color.WHITE)
		material.vertex_color_use_as_albedo = true
		_faces_mesh.material_override = material
		add_child(_faces_mesh, false, Node.INTERNAL_MODE_FRONT)
	var points := PackedVector3Array()
	var colors := PackedColorArray()
	for face: Array in outer_faces(view_low, view_high):
		var side: Vector3i = face[0]
		var from: Vector3 = face[1]
		var to: Vector3 = face[2]
		var color: Color = TAG_COLORS[clampi(face[3], 0, TAG_COLORS.size() - 1)]
		if side == Vector3i.DOWN and absf(from.y - edit_level) < 1e-3:
			color = LEVEL_COLOR
		else:
			# Unshaded, so the sides are told apart by brightness.
			var shade: float = 1.0 if side == Vector3i.DOWN else 0.55 if side == Vector3i.UP \
					else 0.85 if side.x != 0 else 0.7
			color = Color(color.r * shade, color.g * shade, color.b * shade, color.a)
		var corners: Array[Vector3]
		if side.y != 0:
			corners = [from, Vector3(to.x, from.y, from.z), to, Vector3(from.x, from.y, to.z)]
		else:
			corners = [from, Vector3(to.x, from.y, to.z), to, Vector3(from.x, to.y, from.z)]
		for n: int in [0, 1, 2, 0, 2, 3]:
			points.append(corners[n])
			colors.append(color)
	var mesh := ArrayMesh.new()
	if not points.is_empty():
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = points
		arrays[Mesh.ARRAY_COLOR] = colors
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_faces_mesh.mesh = mesh


## The painted blocks round the editor's brush, drawn whole (within the view's heights).
func _update_boxes() -> void:
	if not Engine.is_editor_hint() or not is_inside_tree():
		return
	if _boxes_mesh == null:
		_boxes_mesh = MultiMeshInstance3D.new()
		_boxes_mesh.name = "Boxes"
		_boxes_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var material := CaveField.preview_material(Color.WHITE)
		material.vertex_color_use_as_albedo = true
		_boxes_mesh.material_override = material
		add_child(_boxes_mesh, false, Node.INTERNAL_MODE_FRONT)
	var near: Array[Transform3D] = []
	var tints: Array[Color] = []
	if cursor.size != Vector3.ZERO:
		var from := Vector2i(floori(cursor.position.x / block) - 1, floori(cursor.position.z / block) - 1)
		var to := Vector2i(ceili(cursor.end.x / block), ceili(cursor.end.z / block))
		for z: int in range(from.y, to.y + 1):
			for x: int in range(from.x, to.x + 1):
				for span: Vector3 in columns.get(Vector2i(x, z), PackedVector3Array()):
					var a: float = maxf(span.x, view_low)
					var b: float = minf(span.y, view_high)
					if b <= a:
						continue
					var size := Vector3(block, b - a, block)
					var center := Vector3((x + 0.5) * block, (a + b) * 0.5, (z + 0.5) * block)
					near.append(Transform3D(Basis.from_scale(size * 0.98), center))
					var tint: Color = TAG_COLORS[clampi(int(span.z), 0, TAG_COLORS.size() - 1)]
					tints.append(Color(tint, 0.15))
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = BoxMesh.new()  # 1 m, scaled to each span
	multimesh.instance_count = near.size()
	for n: int in near.size():
		multimesh.set_instance_transform(n, near[n])
		multimesh.set_instance_color(n, tints[n])
	_boxes_mesh.multimesh = multimesh


## A grid of the columns at the editor's floor height, round the painting.
func _update_level() -> void:
	if not Engine.is_editor_hint() or not is_inside_tree():
		return
	if _level_mesh == null:
		_level_mesh = MeshInstance3D.new()
		_level_mesh.name = "Level"
		_level_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_level_mesh.material_override = CaveField.preview_material(Color(1, 1, 0.4, 0.5))
		add_child(_level_mesh, false, Node.INTERNAL_MODE_FRONT)
	_level_mesh.visible = not is_nan(edit_level)
	if not _level_mesh.visible:
		return
	var box: AABB = painted_box()
	var from := Vector2i(-10, -10)
	var to := Vector2i(10, 10)
	if box.size != Vector3.ZERO:
		from = Vector2i(floori(box.position.x / block) - 10, floori(box.position.z / block) - 10)
		to = Vector2i(ceili(box.end.x / block) + 10, ceili(box.end.z / block) + 10)
	var lines := ImmediateMesh.new()
	lines.surface_begin(Mesh.PRIMITIVE_LINES)
	for x: int in range(from.x, to.x + 1):
		lines.surface_add_vertex(Vector3(x * block, edit_level, from.y * block))
		lines.surface_add_vertex(Vector3(x * block, edit_level, to.y * block))
	for z: int in range(from.y, to.y + 1):
		lines.surface_add_vertex(Vector3(from.x * block, edit_level, z * block))
		lines.surface_add_vertex(Vector3(to.x * block, edit_level, z * block))
	lines.surface_end()
	_level_mesh.mesh = lines


func _update_cursor() -> void:
	if not Engine.is_editor_hint() or not is_inside_tree():
		return
	if _cursor_mesh == null:
		_cursor_mesh = MeshInstance3D.new()
		_cursor_mesh.name = "Cursor"
		_cursor_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_cursor_mesh.mesh = BoxMesh.new()
		_cursor_mesh.material_override = CaveField.preview_material(Color.WHITE)
		add_child(_cursor_mesh, false, Node.INTERNAL_MODE_FRONT)
	(_cursor_mesh.material_override as StandardMaterial3D).albedo_color = \
			Color(1, 0.1, 0.1, 0.5) if cursor_warn else Color(1, 1, 1, 0.3)
	_cursor_mesh.visible = cursor.size != Vector3.ZERO
	_cursor_mesh.position = cursor.get_center()
	_cursor_mesh.scale = cursor.size.max(Vector3.ONE * 0.01)
