@tool
class_name CaveChannel
extends Path3D
## A bed cut into a drawn room's floor along a line: where water ran through it, or still does. A child of the CaveRoom
## whose floor it cuts. The curve, seen from above, is its line; the points' heights do not matter. Take it from where
## the water came in to where it left: on through both walls it looks like a stream's, an end inside the room slopes up
## out of it. The cave editor's Channel button draws one by clicks on the floor.
##
## It runs from its higher end to its lower and never uphill: `depth` under the floor, and deeper
## where the floor rises in its way (a mound, a swell). Its banks slope the same everywhere, so
## where it is cut deeper it is wider. Not a shape of its own: the room's floor is cut
## (CaveRoom.prepare), so pillars, the map and the layout check all know of it.

## The bed's flat bottom is this share of the width.
const BED: float = 0.3
## The line is read at places about this far apart, in metres.
const STEP: float = 1.0
## The edge at the top of the banks is rounded over this much of the height, in metres.
const EDGE: float = 0.5

## From bank to bank at the top, where it is `depth` deep, in metres.
@export_range(1.0, 20.0, 0.1, "or_greater") var width: float = 6.0:
	set(value):
		width = value
		_tell()
## Under the floor, in metres.
@export_range(0.1, 8.0, 0.1, "or_greater") var depth: float = 1.2:
	set(value):
		depth = value
		_tell()
## How far it winds off the line, and its banks with it, in metres.
@export_range(0.0, 5.0, 0.1) var unevenness: float = 1.0:
	set(value):
		unevenness = value
		_tell()
## Another number, other bends.
@export var shape_seed: int = 1:
	set(value):
		shape_seed = value
		_tell()


func _ready() -> void:
	if Engine.is_editor_hint():
		CaveMap.own_curve(self)
		if not curve_changed.is_connected(_tell):
			curve_changed.connect(_tell)
		set_notify_local_transform(true)
		_tell()


func _notification(what: int) -> void:
	if (what == NOTIFICATION_LOCAL_TRANSFORM_CHANGED or what == NOTIFICATION_EXIT_TREE) and Engine.is_editor_hint():
		_tell()


## Has the room drawn again (editor).
func _tell() -> void:
	if Engine.is_editor_hint() and get_parent() is CaveRoom:
		(get_parent() as CaveRoom)._update_preview()


## The room whose floor it cuts, if it is under one.
func room() -> CaveRoom:
	return get_parent() as CaveRoom


## Draws it through these places in the room's space (their heights do not matter), curving from
## one to the next.
func set_line(points: PackedVector3Array) -> void:
	var to_own: Transform3D = transform.affine_inverse()
	var own: Array[Vector3] = []
	for at: Vector3 in points:
		own.append(to_own * at)
	curve = CaveSketch.smooth_curve(own)


## The curve's points in the room's space.
func line_points() -> PackedVector3Array:
	var found := PackedVector3Array()
	if curve != null:
		for n: int in curve.point_count:
			found.append(transform * curve.get_point_position(n))
	return found


## Its line seen from above, in the room's space, at places STEP apart (empty with fewer than two
## points).
func line() -> PackedVector2Array:
	var found := PackedVector2Array()
	if curve == null or curve.point_count < 2:
		return found
	var length: float = curve.get_baked_length()
	var count: int = maxi(1, ceili(length / STEP))
	for k: int in count + 1:
		var at: Vector3 = transform * curve.sample_baked(length * k / count, true)
		found.append(Vector2(at.x, at.z))
	return found


## Everything the cut depends on: for the room's lattice and the key of a cell's bake.
func state() -> Array:
	return [width, depth, unevenness, shape_seed, line()]


## How steep its banks are, in degrees.
func bank_degrees() -> float:
	return rad_to_deg(atan(_bank_slope()))


func _bank_slope() -> float:
	return depth / maxf(width * 0.5 * (1.0 - BED), 0.05)


## The heights of the bed's bottom along the line (line()), over a floor given at those places:
## never uphill, from the higher end to the lower.
func bed(floors: PackedFloat32Array) -> PackedFloat32Array:
	var found := PackedFloat32Array()
	found.resize(floors.size())
	var count: int = floors.size()
	var backward: bool = count > 0 and floors[count - 1] > floors[0]
	var lowest: float = INF
	for k: int in count:
		var n: int = count - 1 - k if backward else k
		lowest = minf(lowest, floors[n] - depth)
		found[n] = lowest
	return found


## The floor's heights at a lattice's points, in the room's space, with the channel cut into them.
func cut(floors: PackedFloat32Array, size: Vector2i, origin: Vector2, spacing: float) -> PackedFloat32Array:
	var places: PackedVector2Array = line()
	if places.is_empty() or floors.is_empty():
		return floors
	var under := PackedFloat32Array()
	var highest: float = -INF
	for value: float in floors:
		highest = maxf(highest, value)
	for at: Vector2 in places:
		var g: Vector2 = ((at - origin) / spacing).clamp(Vector2.ZERO, Vector2(size) - Vector2(1.001, 1.001))
		var low := Vector2i(g.floor())
		var t: Vector2 = g - Vector2(low)
		var base: int = low.x + low.y * size.x
		under.append(lerpf(lerpf(floors[base], floors[base + 1], t.x), lerpf(floors[base + size.x], floors[base + size.x + 1], t.x), t.y))
	var bottom: PackedFloat32Array = bed(under)
	var half_bed: float = width * 0.5 * BED
	var slope: float = _bank_slope()
	# The banks' height at each point: over the nearest of the line's pieces, the point first
	# moved by noise, so that the line winds and the banks with it.
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.seed = shape_seed
	noise.frequency = 0.5 / maxf(width * 1.8, 2.0)  # long bends: short ones would steepen the banks
	noise.fractal_octaves = 2
	noise.fractal_gain = 0.4
	var banks := PackedFloat32Array()
	banks.resize(floors.size())
	banks.fill(INF)
	for n: int in places.size() - 1:
		var a: Vector2 = places[n]
		var ab: Vector2 = places[n + 1] - a
		var reach: float = half_bed + (highest - minf(bottom[n], bottom[n + 1]) + EDGE) / slope + unevenness
		var from: Vector2i = Vector2i(((a.min(places[n + 1]) - Vector2.ONE * reach - origin) / spacing).floor()).max(Vector2i.ZERO)
		var to: Vector2i = Vector2i(((a.max(places[n + 1]) + Vector2.ONE * reach - origin) / spacing).ceil()).min(size - Vector2i.ONE)
		for k: int in range(from.y, to.y + 1):
			for i: int in range(from.x, to.x + 1):
				var q: Vector2 = origin + Vector2(i, k) * spacing
				if unevenness > 0.0:
					q += Vector2(noise.get_noise_2d(q.x, q.y), noise.get_noise_2d(q.x + 217.0, q.y - 131.0)) * 1.7 * unevenness
				var t: float = clampf((q - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
				var off: float = q.distance_to(a + ab * t)
				var bank: float = lerpf(bottom[n], bottom[n + 1], t) + maxf(off - half_bed, 0.0) * slope
				var index: int = i + k * size.x
				banks[index] = minf(banks[index], bank)
	var found := PackedFloat32Array()
	found.resize(floors.size())
	for n: int in floors.size():
		found[n] = floors[n] if banks[n] == INF else CaveField.smooth_min(floors[n], banks[n], EDGE)
	return found
