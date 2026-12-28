class_name CaveRoof
extends RefCounted
## Sums on a drawn room's roof (CaveRoom): for a roof that is highest at one place (PEAKED) or
## along a line (RIDGED), how much of the way from the walls' tops to its full height it is at
## each place of a lattice. The flat roof and the dome are CaveRoom's own.

## The roof is smoothed over about this far, in metres: the distance to the walls has a crease
## wherever two walls are as near. Less for a ridge, which is meant to be narrow.
const PEAK_SMOOTH: float = 2.0
const RIDGE_SMOOTH: float = 1.0
## Over 1 a ridge's sides curve in toward its top, as those of a widened crack do.
const RIDGE_CURVE: float = 1.25
## A ridge comes down to the walls' tops at its ends over about this share of the room's reach.
const RIDGE_ENDS: float = 0.15
## The bends of a winding ridge are about this long, in metres.
const RIDGE_BEND: float = 12.0


## Highest at a place, and lower the nearer a wall is and the further that place: a dome with its
## top there. inside: how far each of the lattice's points is inside the walls' tops (0 or less:
## outside them).
static func peak(inside: PackedFloat32Array, size: Vector2i, origin: Vector2, spacing: float, at: Vector2) -> PackedFloat32Array:
	var found := PackedFloat32Array()
	found.resize(inside.size())
	for n: int in inside.size():
		if inside[n] > 0.0:
			var q: Vector2 = origin + Vector2(n % size.x, n / size.x) * spacing
			var share: float = inside[n] / (inside[n] + q.distance_to(at))
			found[n] = 1.0 - (1.0 - share) * (1.0 - share)
	return _finished(found, inside, size, spacing, PEAK_SMOOTH)


## Highest along a line through a place, wound off it by up to `winding` metres, and sloping down
## from it to the walls on either side: rock that broke along a crack.
static func ridge(inside: PackedFloat32Array, size: Vector2i, origin: Vector2, spacing: float, at: Vector2,
		along: Vector2, winding: float, seed_: int) -> PackedFloat32Array:
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.seed = seed_
	noise.frequency = 0.5 / RIDGE_BEND
	noise.fractal_octaves = 2
	noise.fractal_gain = 0.4
	var reach: float = 0.0
	for value: float in inside:
		reach = maxf(reach, value)
	var found := PackedFloat32Array()
	found.resize(inside.size())
	for n: int in inside.size():
		if inside[n] > 0.0:
			var q: Vector2 = origin + Vector2(n % size.x, n / size.x) * spacing - at
			var off: float = q.dot(along.orthogonal())
			if winding > 0.0:
				off -= clampf(noise.get_noise_1d(q.dot(along)) * 1.7, -1.0, 1.0) * winding
			found[n] = pow(inside[n] / (inside[n] + absf(off) + reach * RIDGE_ENDS), RIDGE_CURVE)
	return _finished(found, inside, size, spacing, RIDGE_SMOOTH)


## Smoothed, nothing at the walls (smoothing carries a little out to them), and 1 at its highest.
static func _finished(shares: PackedFloat32Array, inside: PackedFloat32Array, size: Vector2i, spacing: float,
		smooth: float) -> PackedFloat32Array:
	var reach: int = roundi(smooth * 0.5 / spacing)
	var found: PackedFloat32Array = CaveFloor.blurred(CaveFloor.blurred(shares, size, reach), size, reach)
	var most: float = 1e-3
	for n: int in found.size():
		found[n] *= smoothstep(0.0, smooth * 0.6, inside[n])
		most = maxf(most, found[n])
	for n: int in found.size():
		found[n] /= most
	return found


## A polygon's middle (its centre of area) and the way it is longest (a unit vector). Unlike the
## place furthest from the walls, neither jumps when a corner is moved a little.
static func middle_and_length(polygon: PackedVector2Array) -> PackedVector2Array:
	var area: float = 0.0
	var sum := Vector2.ZERO
	var from: Vector2 = polygon[0]  # sums from near it, not from the origin
	for n: int in polygon.size():
		var a: Vector2 = polygon[n] - from
		var b: Vector2 = polygon[(n + 1) % polygon.size()] - from
		var twice: float = a.cross(b)
		area += twice * 0.5
		sum += (a + b) * twice / 6.0
	if absf(area) < 1e-3:
		return PackedVector2Array([from, Vector2.RIGHT])
	var middle: Vector2 = sum / area
	# The area's second moments about the middle: its long way is their main axis.
	var xx: float = 0.0
	var yy: float = 0.0
	var xy: float = 0.0
	for n: int in polygon.size():
		var a: Vector2 = polygon[n] - from - middle
		var b: Vector2 = polygon[(n + 1) % polygon.size()] - from - middle
		var twice: float = a.cross(b) * signf(area)
		xx += twice * (a.x * a.x + a.x * b.x + b.x * b.x) / 12.0
		yy += twice * (a.y * a.y + a.y * b.y + b.y * b.y) / 12.0
		xy += twice * (a.x * b.y + 2.0 * a.x * a.y + 2.0 * b.x * b.y + b.x * a.y) / 24.0
	return PackedVector2Array([from + middle, Vector2.from_angle(0.5 * atan2(2.0 * xy, xx - yy))])
