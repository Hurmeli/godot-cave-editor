class_name CaveOutline
extends RefCounted
## Sums on a room's outline, seen from above (CaveRoom): pushing it in and out into bays and
## noses, and spreading what its points are given (a floor's height, a wall's lean) over the
## room between them.


## The outline pushed up to about `far` metres out and in along its length, in bays and noses
## some `size` metres wide; another seed, other bays. A bay's place comes from where it is,
## not how far along the line, so moving one point leaves the rest of the wall as it was.
static func pushed(polygon: PackedVector2Array, far: float, size: float, seed_: int) -> PackedVector2Array:
	if far <= 0.0 or polygon.size() < 3:
		return polygon
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.seed = seed_
	noise.frequency = 0.5 / maxf(size, 0.5)  # a bay and the nose after it: twice the size
	noise.fractal_octaves = 2
	noise.fractal_gain = 0.35
	var fine: PackedVector2Array = _divided(polygon, clampf(size / 8.0, 0.5, 1.5))
	var ways: PackedVector2Array = outward(fine)
	var found := PackedVector2Array()
	for n: int in fine.size():
		var share: float = clampf(noise.get_noise_2dv(fine[n]) * 1.7, -1.0, 1.0)
		found.append(fine[n] - ways[n] * share * far)
	return _untangled(found)


## The way out of the polygon at each of its corners, whichever way round it goes.
static func outward(polygon: PackedVector2Array) -> PackedVector2Array:
	var count: int = polygon.size()
	var side: float = 1.0 if area(polygon) > 0.0 else -1.0
	var found := PackedVector2Array()
	for n: int in count:
		var along: Vector2 = (polygon[(n + 1) % count] - polygon[(n + count - 1) % count]).normalized()
		found.append(Vector2(along.y, -along.x) * side)
	return found


## The polygon with points no further apart than `spacing` along its edges.
static func _divided(polygon: PackedVector2Array, spacing: float) -> PackedVector2Array:
	var found := PackedVector2Array()
	for n: int in polygon.size():
		var a: Vector2 = polygon[n]
		var b: Vector2 = polygon[(n + 1) % polygon.size()]
		var parts: int = maxi(1, ceili(a.distance_to(b) / spacing))
		for k: int in parts:
			found.append(a.lerp(b, float(k) / parts))
	return found


## A line that crosses itself (a sharp corner pushed in) without its loops: the largest of
## the pieces it falls into.
static func _untangled(polygon: PackedVector2Array) -> PackedVector2Array:
	var best: PackedVector2Array = polygon
	var most: float = 0.0
	for piece: PackedVector2Array in Geometry2D.merge_polygons(polygon, PackedVector2Array()):
		var size: float = absf(area(piece))
		if size > most:
			most = size
			best = piece
	return best


static func area(polygon: PackedVector2Array) -> float:
	var sum: float = 0.0
	for n: int in polygon.size():
		sum += polygon[n].cross(polygon[(n + 1) % polygon.size()])
	return sum * 0.5


## The values at a polygon's corners spread smoothly over it: at a corner its own, along an
## edge evenly from one end's to the other's, a plane where the corners' lie on one (mean value
## coordinates, Hormann and Floater 2006). Where the outline bends in they can go a little past
## the highest and lowest given. Outside the polygon: the nearest edge's.
static func spread(q: Vector2, polygon: PackedVector2Array, values: PackedVector4Array) -> Vector4:
	if not Geometry2D.is_point_in_polygon(q, polygon):
		return at_edge(q, polygon, values)
	var count: int = polygon.size()
	var sum := Vector4.ZERO
	var weights: float = 0.0
	var to_last: Vector2 = polygon[count - 1] - q
	var r_last: float = to_last.length()
	var to_this: Vector2 = polygon[0] - q
	var r_this: float = to_this.length()
	# The half angle's tangent between the lines to two corners next to each other.
	var before: float = _half_tangent(to_last, r_last, to_this, r_this)
	for n: int in count:
		var next: int = n + 1 if n + 1 < count else 0
		var to_next: Vector2 = polygon[next] - q
		var r_next: float = to_next.length()
		if r_this < 1e-4:
			return values[n]
		var after: float = _half_tangent(to_this, r_this, to_next, r_next)
		if is_inf(after):  # on the edge between them
			return values[n].lerp(values[next], r_this / maxf(r_this + r_next, 1e-6))
		var weight: float = (before + after) / r_this
		sum += values[n] * weight
		weights += weight
		before = after
		to_this = to_next
		r_this = r_next
	if absf(weights) < 1e-9:
		return at_edge(q, polygon, values)
	return sum / weights


static func _half_tangent(a: Vector2, a_length: float, b: Vector2, b_length: float) -> float:
	var under: float = a_length * b_length + a.dot(b)
	if under < 1e-7:
		return INF
	return a.cross(b) / under


## The values of the edges round a point, the nearer the more: by an edge its own (where it is
## nearest), blended smoothly where several are about as near. What belongs to a wall, such as
## its lean, is spread like this, or it would change as the wall comes in over the floor.
static func nearby(q: Vector2, polygon: PackedVector2Array, values: PackedVector4Array) -> Vector4:
	var sum := Vector4.ZERO
	var weights: float = 0.0
	var count: int = polygon.size()
	for n: int in count:
		var next: int = n + 1 if n + 1 < count else 0
		var a: Vector2 = polygon[n]
		var ab: Vector2 = polygon[next] - a
		var t: float = clampf((q - a).dot(ab) / maxf(ab.length_squared(), 1e-9), 0.0, 1.0)
		var d: float = q.distance_squared_to(a + ab * t)
		var weight: float = 1.0 / maxf(d * d, 1e-9)
		sum += values[n].lerp(values[next], t) * weight
		weights += weight
	return sum / weights


## The value where a polygon's edge is nearest a point.
static func at_edge(q: Vector2, polygon: PackedVector2Array, values: PackedVector4Array) -> Vector4:
	var best: float = INF
	var found := Vector4.ZERO
	var count: int = polygon.size()
	for n: int in count:
		var next: int = (n + 1) % count
		var a: Vector2 = polygon[n]
		var ab: Vector2 = polygon[next] - a
		var t: float = clampf((q - a).dot(ab) / maxf(ab.length_squared(), 1e-9), 0.0, 1.0)
		var d: float = q.distance_squared_to(a + ab * t)
		if d < best:
			best = d
			found = values[n].lerp(values[next], t)
	return found
