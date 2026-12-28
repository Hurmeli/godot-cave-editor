class_name CaveBounceBaker
extends RefCounted
## Works out how a cave's rock throws back the light of the lamps in it (CaveBounce), from the air of the
## whole cave (CaveSky). In metre cubes: each cube of rock beside air is a patch, lit by the lamps it
## sees. Then, from the middle of every value of the picture, RAYS lines go out to the patches round it,
## and what they give back is the light there; that lights the patches again, BOUNCES times over.

const CUBE: float = 1.0
const RAYS: int = 128
const BOUNCES: int = 4
## What bare rock throws back of each colour (cave_rock.gdshader's rock_color, linear).
const ROCK := Color(0.38, 0.342, 0.301)
## A lamp this near the end of a line of sight is seen (metres): it stands close to the rock.
const NEAR: float = 1.3

## Light under this is none.
const LEAST: float = 0.0004
## So many patches or values go to a thread at a time.
const SHARE: int = 256
## What a cube is that is no patch: in the air, or in rock with none beside it.
const AIR: int = -1
const IN_ROCK: int = -2

## The cave in cubes: which patch each is, or what else; and which of them are air.
var _low: Vector3
var _size: Vector3i
var _cubes := PackedInt32Array()
var _airs := PackedInt32Array()
## The patches: their middles, the way they face, and what falls on them straight from the lamps.
var _places := PackedVector3Array()
var _normals := PackedVector3Array()
var _lit := PackedVector3Array()
## Of every value of the picture, how many of its eight cubes are air. Then of those with any: which it
## is, where its lines start, that it has every so-manieth of them, its light and which side that is from.
var _air := PackedByteArray()
var _values := PackedInt32Array()
var _starts := PackedVector3Array()
var _every := PackedInt32Array()
var _light := PackedVector3Array()
var _ways := PackedVector3Array()


## A lamp for of(): where it is in the cave's space, what it gives at a metre, how far it reaches and how
## it thins on the way (LightLevel.shines).
static func lamp(from: OmniLight3D, at: Vector3) -> Dictionary:
	var color: Color = from.light_color.srgb_to_linear() * from.light_energy
	return {"at": at, "gives": Vector3(color.r, color.g, color.b), "reach": from.omni_range, "thins": from.omni_attenuation}


## Null if there are no lamps. dark(place) -> bool: rock there throws nothing back (it lies under lava).
static func of(sky: CaveSky, lamps: Array[Dictionary], dark: Callable = Callable()) -> CaveBounce:
	if lamps.is_empty():
		return null
	var baker := CaveBounceBaker.new()
	baker._cut(sky)
	baker._shine(lamps, dark)
	var made: CaveBounce = baker._gather(sky)
	_mark(made, lamps)
	return made


## How near the crystals are ("crystal" of a lamp).
static func _mark(made: CaveBounce, lamps: Array[Dictionary]) -> void:
	const KNOWN: float = CaveBounce.CRYSTALS_KNOWN
	for one: Dictionary in lamps:
		if not one.get("crystal", false):
			continue
		var at: Vector3 = (one["at"] as Vector3) - made.low
		var lo := Vector3i(((at - Vector3.ONE * KNOWN) / CavePicture.STEP).floor()).max(Vector3i.ZERO)
		var hi := Vector3i(((at + Vector3.ONE * KNOWN) / CavePicture.STEP).ceil()).min(made.size)
		for z: int in range(lo.z, hi.z):
			for y: int in range(lo.y, hi.y):
				for x: int in range(lo.x, hi.x):
					var n: int = x + made.size.x * (y + made.size.y * z)
					var off: float = at.distance_to((Vector3(x, y, z) + Vector3.ONE * 0.5) * CavePicture.STEP)
					var near: int = roundi(maxf(1.0 - off / KNOWN, 0.0) * made.light.decode_half(n * CaveBounce.LIGHT_BYTES + 6) * 255.0)
					made.ways[n * CaveBounce.WAY_BYTES + 3] = maxi(made.ways[n * CaveBounce.WAY_BYTES + 3], near)


static func _in_parallel(count: int, each: Callable) -> void:
	if count > 0:
		WorkerThreadPool.wait_for_group_task_completion(WorkerThreadPool.add_group_task(each, count))


## The cave in cubes, and the patches of its rock.
func _cut(sky: CaveSky) -> void:
	_low = sky.low
	_size = Vector3i((Vector3(sky.whole) * sky.cell / CUBE).ceil())
	var plane: int = _size.x * _size.y
	_cubes.resize(plane * _size.z)
	_cubes.fill(IN_ROCK)
	var parts: Array = sky.air.keys()
	var airs: Array[PackedInt32Array] = []
	airs.resize(parts.size())
	_in_parallel(parts.size(), func(part: int) -> void: airs[part] = _air_of(sky, parts[part]))
	for air: PackedInt32Array in airs:
		for n: int in air:
			_cubes[n] = AIR
		_airs.append_array(air)
	var shares: int = ceili(_airs.size() / float(SHARE))
	var found: Array[PackedInt32Array] = []  # the rock beside them
	found.resize(shares)
	_in_parallel(shares, func(share: int) -> void:
		var here := PackedInt32Array()
		for k: int in range(share * SHARE, mini((share + 1) * SHARE, _airs.size())):
			var n: int = _airs[k]
			var x: int = n % _size.x
			var y: int = (n / _size.x) % _size.y
			var z: int = n / plane
			for m: int in [n - 1 if x > 0 else n, n + 1 if x < _size.x - 1 else n, n - _size.x if y > 0 else n, n + _size.x if y < _size.y - 1 else n,
					n - plane if z > 0 else n, n + plane if z < _size.z - 1 else n]:
				if _cubes[m] == IN_ROCK:
					here.append(m)
		found[share] = here)
	for here: PackedInt32Array in found:
		for n: int in here:
			if _cubes[n] == IN_ROCK:
				_cubes[n] = _places.size()
				_places.append(_middle(n))
	var faces: Array[PackedVector3Array] = []
	faces.resize(ceili(_places.size() / float(SHARE)))
	_in_parallel(faces.size(), func(share: int) -> void:
		var some := PackedVector3Array()
		for k: int in range(share * SHARE, mini((share + 1) * SHARE, _places.size())):
			some.append(_toward_air(_places[k]))
		faces[share] = some)
	for some: PackedVector3Array in faces:
		_normals.append_array(some)


## The cubes in the air in one part of the whole grid: those whose middles are.
func _air_of(sky: CaveSky, part: Vector3i) -> PackedInt32Array:
	var found := PackedInt32Array()
	var lo: Vector3i = sky.ranges[part][0]
	var hi: Vector3i = sky.ranges[part][1]
	var size: Vector3i = hi - lo
	var mask: PackedByteArray = sky.air[part]
	if mask.count(1) == 0:
		return found
	var first := Vector3i((Vector3(lo) * sky.cell / CUBE).floor())
	var last := Vector3i((Vector3(hi) * sky.cell / CUBE).floor()).min(_size - Vector3i.ONE)
	for z: int in range(first.z, last.z + 1):
		for y: int in range(first.y, last.y + 1):
			for x: int in range(first.x, last.x + 1):
				var p: Vector3i = Vector3i(((Vector3(x, y, z) + Vector3.ONE * 0.5) * CUBE / sky.cell).floor()).min(sky.whole - Vector3i.ONE) - lo
				if p.x >= 0 and p.y >= 0 and p.z >= 0 and p.x < size.x and p.y < size.y and p.z < size.z \
						and mask[p.x + size.x * (p.y + size.y * p.z)] == 1:
					found.append(x + _size.x * (y + _size.y * z))
	return found


func _middle(n: int) -> Vector3:
	return _low + (Vector3(n % _size.x, (n / _size.x) % _size.y, n / (_size.x * _size.y)) + Vector3.ONE * 0.5) * CUBE


## Which way the rock of a patch faces: to the air within two cubes of it.
func _toward_air(at: Vector3) -> Vector3:
	var c := Vector3i(((at - _low) / CUBE).floor())
	var sum := Vector3.ZERO
	var beside := Vector3.ZERO
	for dz: int in range(maxi(-2, -c.z), mini(2, _size.z - 1 - c.z) + 1):
		for dy: int in range(maxi(-2, -c.y), mini(2, _size.y - 1 - c.y) + 1):
			for dx: int in range(maxi(-2, -c.x), mini(2, _size.x - 1 - c.x) + 1):
				if _cubes[c.x + dx + _size.x * (c.y + dy + _size.y * (c.z + dz))] == AIR:
					var off := Vector3(dx, dy, dz)
					sum += off / off.length_squared()
					if off.length_squared() == 1.0:
						beside = off
	return (sum if sum.length() > 0.1 else beside).normalized()  # air on both sides of it: to one of them


## The first cube of rock on a line, or -1 where it leaves the cave or goes on for `far` metres.
func _meets(from: Vector3, way: Vector3, far: float) -> int:
	var p: Vector3 = (from - _low) / CUBE
	var x: int = floori(p.x)
	var y: int = floori(p.y)
	var z: int = floori(p.z)
	var width: int = _size.x
	var height: int = _size.y
	var depth: int = _size.z
	if x < 0 or y < 0 or z < 0 or x >= width or y >= height or z >= depth:
		return -1
	var plane: int = width * height
	var n: int = x + width * y + plane * z
	var step_x: int = 1 if way.x > 0.0 else -1
	var step_y: int = 1 if way.y > 0.0 else -1
	var step_z: int = 1 if way.z > 0.0 else -1
	# How far along the line (cubes) it crosses the next side across each axis, and from there to the next.
	var over_x: float = INF if way.x == 0.0 else absf(1.0 / way.x)
	var over_y: float = INF if way.y == 0.0 else absf(1.0 / way.y)
	var over_z: float = INF if way.z == 0.0 else absf(1.0 / way.z)
	var next_x: float = INF if way.x == 0.0 else over_x * (x + 1.0 - p.x if step_x > 0 else p.x - x)
	var next_y: float = INF if way.y == 0.0 else over_y * (y + 1.0 - p.y if step_y > 0 else p.y - y)
	var next_z: float = INF if way.z == 0.0 else over_z * (z + 1.0 - p.z if step_z > 0 else p.z - z)
	var end: float = far / CUBE
	while true:
		if _cubes[n] != AIR:
			return n
		if next_x < next_y and next_x < next_z:
			if next_x > end:
				return -1
			x += step_x
			if x < 0 or x >= width:
				return -1
			n += step_x
			next_x += over_x
		elif next_y < next_z:
			if next_y > end:
				return -1
			y += step_y
			if y < 0 or y >= height:
				return -1
			n += step_y * width
			next_y += over_y
		else:
			if next_z > end:
				return -1
			z += step_z
			if z < 0 or z >= depth:
				return -1
			n += step_z * plane
			next_z += over_z
	return -1


## The lamps' own light on each patch.
func _shine(lamps: Array[Dictionary], dark: Callable) -> void:
	var parts: Array[PackedVector3Array] = []
	parts.resize(ceili(_places.size() / float(SHARE)))
	_in_parallel(parts.size(), func(part: int) -> void:
		var lit := PackedVector3Array()
		for k: int in range(part * SHARE, mini((part + 1) * SHARE, _places.size())):
			var sum := Vector3.ZERO
			var from: Vector3 = _places[k] + _normals[k] * CUBE * 1.2
			if not dark.is_valid() or not dark.call(from):
				for one: Dictionary in lamps:
					var to: Vector3 = (one["at"] as Vector3) - _places[k]
					var far: float = to.length()
					var reach: float = one["reach"]
					var faces: float = to.dot(_normals[k]) / maxf(far, 0.01)
					if far >= reach or faces <= 0.0:
						continue
					var line: Vector3 = (one["at"] as Vector3) - from
					if line.length() > NEAR and _meets(from, line.normalized(), line.length() - NEAR) >= 0:
						continue
					sum += (one["gives"] as Vector3) * faces * pow(1.0 - pow(far / reach, 4.0), 2.0) * pow(maxf(far, 0.5), -float(one["thins"]))
			lit.append(sum)
		parts[part] = lit)
	for lit: PackedVector3Array in parts:
		_lit.append_array(lit)


## The picture, from the light in every value of it that has air.
func _gather(sky: CaveSky) -> CaveBounce:
	var made := CaveBounce.new()
	made.name = "Bounce"
	made.low = _low
	made.size = Vector3i((Vector3(sky.whole) * sky.cell / CavePicture.STEP).ceil())
	var out := PackedVector3Array()
	for k: int in RAYS:
		var up: float = 1.0 - (k + 0.5) * 2.0 / RAYS
		var turn: float = k * 2.399963  # the golden angle
		var across: float = sqrt(1.0 - up * up)
		out.append(Vector3(cos(turn) * across, up, sin(turn) * across))
	_fill(made)
	var parts: int = ceili(_values.size() / float(SHARE))
	var ends: Array[PackedInt32Array] = []  # the cube each line of them ends at
	ends.resize(parts)
	_in_parallel(parts, func(part: int) -> void:
		var end := PackedInt32Array()
		for v: int in range(part * SHARE, mini((part + 1) * SHARE, _values.size())):
			for k: int in range(0, RAYS, _every[v]):
				end.append(_meets(_starts[v], out[k], INF))
		ends[part] = end)
	var before: PackedInt32Array = _before_patches(made)
	_light.resize(_values.size())
	_ways.resize(_values.size())
	var rock := Vector3(ROCK.r, ROCK.g, ROCK.b)
	var gives := PackedVector3Array()  # each patch
	gives.resize(_places.size())
	for bounce: int in BOUNCES:
		for k: int in _places.size():
			var v: int = before[k]
			gives[k] = (_lit[k] + (_light[v] * maxf(1.0 + 2.0 * _ways[v].dot(_normals[k]), 0.0) if v >= 0 else Vector3.ZERO)) * rock
		var lights: Array[PackedVector3Array] = []
		var ways: Array[PackedVector3Array] = []
		lights.resize(parts)
		ways.resize(parts)
		_in_parallel(parts, func(part: int) -> void:
			var some := PackedVector3Array()
			var from := PackedVector3Array()
			var end: PackedInt32Array = ends[part]
			var e: int = 0
			for v: int in range(part * SHARE, mini((part + 1) * SHARE, _values.size())):
				var sum := Vector3.ZERO
				var side := Vector3.ZERO
				for k: int in range(0, RAYS, _every[v]):
					if end[e] >= 0:
						var given: Vector3 = gives[_cubes[end[e]]]
						sum += given
						side += out[k] * (given.x + given.y + given.z)
					e += 1
				some.append(sum * _every[v] / RAYS)
				from.append(side / maxf(sum.x + sum.y + sum.z, 1e-9))
			lights[part] = some
			ways[part] = from)
		_light.clear()
		_ways.clear()
		for part: int in parts:
			_light.append_array(lights[part])
			_ways.append_array(ways[part])
	_write(made)
	return made


## The values with air in them, how much, where lines start in each, and how many: fewer far from any
## rock, where only somebody on a rope ever sees by them.
func _fill(made: CaveBounce) -> void:
	var count: int = made.size.x * made.size.y * made.size.z
	_air.resize(count)
	var starts := PackedVector3Array()
	var off := PackedFloat32Array()  # how far from its middle that is
	starts.resize(count)
	off.resize(count)
	off.fill(INF)
	for n: int in _airs:
		var at: Vector3 = _middle(n)
		var value: int = made.value_at(at)
		var middle: Vector3 = _low + (((at - _low) / CavePicture.STEP).floor() + Vector3.ONE * 0.5) * CavePicture.STEP
		var far: float = at.distance_squared_to(middle)
		_air[value] += 1
		if far < off[value]:
			off[value] = far
			starts[value] = at
	var plane: int = made.size.x * made.size.y
	for value: int in count:
		if _air[value] == 0:
			continue
		var c := Vector3i(value % made.size.x, (value / made.size.x) % made.size.y, value / plane)
		var open: bool = c.clamp(Vector3i.ONE, made.size - Vector3i.ONE * 2) == c
		for k: int in 27 if open else 0:
			open = open and _air[value + k % 3 - 1 + made.size.x * ((k / 3) % 3 - 1) + plane * (k / 9 - 1)] == 8
		_values.append(value)
		_starts.append(starts[value])
		_every.append(4 if open else 1)


## Which of the values lies before each patch, -1 if none with air in it does.
func _before_patches(made: CaveBounce) -> PackedInt32Array:
	var which := PackedInt32Array()
	which.resize(_air.size())
	for v: int in _values.size():
		which[_values[v]] = v
	var found := PackedInt32Array()
	for k: int in _places.size():
		var before: int = -1
		for far: float in [1.5, 1.0, 2.2]:
			var value: int = made.value_at(_places[k] + _normals[k] * far)
			if value >= 0 and _air[value] > 0:
				before = which[value]
				break
		found.append(before)
	return found


## What was found, of the part of the cave that has any light.
func _write(made: CaveBounce) -> void:
	var lit := AABB()
	for v: int in _values.size():
		if maxf(_light[v].x, maxf(_light[v].y, _light[v].z)) > LEAST:
			var one := AABB(Vector3(_values[v] % made.size.x, (_values[v] / made.size.x) % made.size.y, _values[v] / (made.size.x * made.size.y)), Vector3.ONE)
			lit = one if not lit.has_volume() else lit.merge(one)
	var whole: Vector3i = made.size
	var first := Vector3i(lit.position)
	made.low += lit.position * CavePicture.STEP
	made.size = Vector3i(lit.size).max(Vector3i.ONE)
	var count: int = made.size.x * made.size.y * made.size.z
	made.light.resize(count * CaveBounce.LIGHT_BYTES)
	made.ways.resize(count * CaveBounce.WAY_BYTES)
	for v: int in _values.size():
		var c: Vector3i = Vector3i(_values[v] % whole.x, (_values[v] / whole.x) % whole.y, _values[v] / (whole.x * whole.y)) - first
		if c.clamp(Vector3i.ZERO, made.size - Vector3i.ONE) != c:
			continue
		var n: int = c.x + made.size.x * (c.y + made.size.y * c.z)
		var share: float = _air[_values[v]] / 8.0
		for k: int in 3:
			made.light.encode_half(n * CaveBounce.LIGHT_BYTES + k * 2, _light[v][k] * share)
			made.ways[n * CaveBounce.WAY_BYTES + k] = roundi((_ways[v][k] * 0.5 + 0.5) * share * 255.0)
		made.light.encode_half(n * CaveBounce.LIGHT_BYTES + 6, share)
