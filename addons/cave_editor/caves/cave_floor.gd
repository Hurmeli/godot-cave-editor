class_name CaveFloor
extends RefCounted
## Sums on a drawn room's floor (CaveRoom): how much higher or lower than its points say it is at
## each place of a lattice, from a mound or a bowl in the middle and from swells all over. A
## channel's cut is CaveChannel's. All of it eases to nothing at the walls (not a channel's), so
## that a passage that came in level with the floor still does.

## Swells are at their full height this far from the walls, in metres.
const SWELLS_FROM: float = 5.0
## The middle's shape is smoothed over about this far, in metres: the distance to the walls has a
## crease wherever two walls are as near.
const SMOOTH: float = 2.0


## How much the floor rises at each of the lattice's points. inside: how far each is from the
## walls (negative inside them, as CaveRoom's lattice), inradius: the furthest any is.
static func rises(inside: PackedFloat32Array, size: Vector2i, origin: Vector2, spacing: float, inradius: float,
		middle: float, swells: float, swell_size: float, seed_: int) -> PackedFloat32Array:
	var found := PackedFloat32Array()
	found.resize(inside.size())
	if middle != 0.0:
		var share := PackedFloat32Array()
		share.resize(inside.size())
		for n: int in inside.size():
			share[n] = smoothstep(0.0, 1.0, clampf(-inside[n] / inradius, 0.0, 1.0))
		share = blurred(blurred(share, size, roundi(SMOOTH * 0.5 / spacing)), size, roundi(SMOOTH * 0.5 / spacing))
		var most: float = 0.0
		for value: float in share:
			most = maxf(most, value)
		for n: int in inside.size():
			if inside[n] < 0.0:
				# Smoothing carries a little of it out to the walls: not to them.
				found[n] = middle * share[n] / maxf(most, 1e-3) * smoothstep(0.0, SMOOTH * 0.6, -inside[n])
	if swells > 0.0:
		var noise := FastNoiseLite.new()
		noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		noise.seed = seed_
		noise.frequency = 0.5 / maxf(swell_size, 0.5)  # a rise and the hollow after it: twice the size
		noise.fractal_octaves = 2
		noise.fractal_gain = 0.3
		var full: float = minf(SWELLS_FROM, inradius * 0.7)
		for n: int in inside.size():
			if inside[n] < 0.0:
				var at: Vector2 = origin + Vector2(n % size.x, n / size.x) * spacing
				found[n] += swells * clampf(noise.get_noise_2dv(at) * 1.7, -1.0, 1.0) * smoothstep(0.0, full, -inside[n])
	return found


## The lattice's values averaged over `reach` points either way, along x and then along y.
static func blurred(values: PackedFloat32Array, size: Vector2i, reach: int) -> PackedFloat32Array:
	if reach <= 0:
		return values
	var found: PackedFloat32Array = values
	for along: int in 2:
		var from: PackedFloat32Array = found
		found = PackedFloat32Array()
		found.resize(from.size())
		var count: int = size.x if along == 0 else size.y
		var step: int = 1 if along == 0 else size.x
		var other: int = size.x if along == 0 else 1
		for line: int in (size.y if along == 0 else size.x):
			var first: int = line * other
			var sum: float = 0.0
			for k: int in range(-reach, reach + 1):
				sum += from[first + clampi(k, 0, count - 1) * step]
			for k: int in count:
				found[first + k * step] = sum / (2 * reach + 1)
				sum += from[first + mini(k + reach + 1, count - 1) * step] - from[first + maxi(k - reach, 0) * step]
	return found
