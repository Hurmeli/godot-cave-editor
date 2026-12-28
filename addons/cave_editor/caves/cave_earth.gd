class_name CaveEarth
extends CavePicture
## Where loose ground has gathered on a cave's floors, for the rock shader: worked out by the bake from the air of the
## whole cave. Most in the hollows and at the foot of slopes of wide floors, little in corridors, none on
## what stands up from a floor.

const KIND: StringName = &"cave_earth"
## Floors are looked at in squares this wide (metres), each against those of the same floor so far round it.
const SQUARE: float = 1.0
const ROUND: int = 6
## Neighbours belong to the same floor up to this steep, and a step more (metres).
const STEEP: float = 0.7
const STEP_UP: float = 0.6
## Air over a floor, at least (metres).
const HEADROOM: float = 1.5
## So much of the circle round it is floor in a corridor, and in a room.
const WIDE := Vector2(0.45, 0.7)
## A corridor's share of what a room would have.
const CORRIDOR: float = 0.4
## So far under the floor round it (metres) there is none, and all there can be.
const LOW := Vector2(-0.3, 0.35)

## Two bytes a value: how much there is, times the share of it that is over a floor; and that share.
@export var texels: PackedByteArray = []

var _texture: ImageTexture3D = null


static func of(sky: CaveSky) -> CaveEarth:
	var made := CaveEarth.new()
	made.name = "Earth"
	made.low = sky.low
	made.size = Vector3i((Vector3(sky.whole) * sky.cell / STEP).ceil())
	var floors: Dictionary[Vector2i, PackedFloat32Array] = floors_of(sky)
	var squares: Array[Vector2i] = []
	squares.assign(floors.keys())
	# How wide each floor is and how low it lies; then the widest near it, or a room would be bare by its walls.
	var wide: Array[PackedFloat32Array] = []
	var lies: Array[PackedFloat32Array] = []
	wide.resize(squares.size())
	lies.resize(squares.size())
	WorkerThreadPool.wait_for_group_task_completion(WorkerThreadPool.add_group_task(func(n: int) -> void:
		var here_wide := PackedFloat32Array()
		var here_lies := PackedFloat32Array()
		for height: float in floors[squares[n]]:
			var seen: Vector2 = _look_round(floors, squares[n], height)
			here_wide.append(seen.x)
			here_lies.append(seen.y)
		wide[n] = here_wide
		lies[n] = here_lies, squares.size()))
	var number: Dictionary[Vector2i, int] = {}
	for n: int in squares.size():
		number[squares[n]] = n
	var sums := PackedVector2Array()
	sums.resize(made.size.x * made.size.y * made.size.z)
	for n: int in squares.size():
		for k: int in floors[squares[n]].size():
			var height: float = floors[squares[n]][k]
			var widest: float = wide[n][k]
			for to: Vector2i in [Vector2i(3, 0), Vector2i(-3, 0), Vector2i(0, 3), Vector2i(0, -3), Vector2i(2, 2), Vector2i(-2, 2), Vector2i(2, -2), Vector2i(-2, -2)]:
				var other: int = number.get(squares[n] + to, -1)
				if other >= 0:
					for m: int in floors[squares[other]].size():
						if absf(floors[squares[other]][m] - height) <= STEEP * 3.0 + STEP_UP:
							widest = maxf(widest, wide[other][m])
			var much: float = smoothstep(LOW.x, LOW.y, lies[n][k]) * lerpf(CORRIDOR, 1.0, smoothstep(WIDE.x, WIDE.y, widest))
			# Into the values round a metre over it, where the shader looks.
			var x: int = floori((squares[n].x + 0.5) * SQUARE / STEP)
			var z: int = floori((squares[n].y + 0.5) * SQUARE / STEP)
			var over: float = (height + 1.0 - sky.low.y) / STEP - 0.5
			for y: int in [floori(over), floori(over) + 1]:
				if x < made.size.x and z < made.size.z and y >= 0 and y < made.size.y:
					sums[x + made.size.x * (y + made.size.y * z)] += Vector2(much, 1.0)
	var whole: float = STEP * STEP / (SQUARE * SQUARE)
	made.texels.resize(sums.size() * 2)
	for n: int in sums.size():
		if sums[n].y > 0.0:
			var share: float = 1.0 / maxf(sums[n].y, whole)
			made.texels[n * 2] = roundi(sums[n].x * share * 255.0)
			made.texels[n * 2 + 1] = roundi(sums[n].y * share * 255.0)
	return made


## The floors of a cave: of every square with any (x, z, counted from the grid's corner), how high each is.
static func floors_of(sky: CaveSky) -> Dictionary[Vector2i, PackedFloat32Array]:
	var parts: Array = sky.air.keys().filter(func(part: Vector3i) -> bool: return sky.air[part].has(1))
	var found: Array[Array] = []
	found.resize(parts.size())
	WorkerThreadPool.wait_for_group_task_completion(WorkerThreadPool.add_group_task(
			func(n: int) -> void: found[n] = _floors_in(sky, parts[n]), parts.size()))
	var floors: Dictionary[Vector2i, PackedFloat32Array] = {}
	for some: Array in found:
		for one: Array in some:
			if not floors.has(one[0]):
				floors[one[0]] = PackedFloat32Array()
			floors[one[0]].append(one[1])
	return floors


## Those in one part of the grid: [the square, the height].
static func _floors_in(sky: CaveSky, part: Vector3i) -> Array:
	var some: Array = []
	var lo: Vector3i = sky.ranges[part][0]
	var size: Vector3i = (sky.ranges[part][1] as Vector3i) - lo
	var mask: PackedByteArray = sky.air[part]
	var every: int = roundi(SQUARE / sky.cell)
	var clear: int = ceili(HEADROOM / sky.cell)
	for k: int in range(posmod(every / 2 - lo.z, every), size.z, every):
		for i: int in range(posmod(every / 2 - lo.x, every), size.x, every):
			var column: int = i + size.x * size.y * k
			for j: int in size.y:
				if mask[column + size.x * j] == 0 or (mask[column + size.x * (j - 1)] == 1 if j > 0 else sky.is_air(lo + Vector3i(i, -1, k))):
					continue
				if j == 0 and lo.y == 0:
					continue  # the grid's own bottom
				var free: bool = true
				for up: int in range(1, mini(clear, sky.whole.y - lo.y - j)):  # over the grid is the sky
					if not (mask[column + size.x * (j + up)] == 1 if j + up < size.y else sky.is_air(lo + Vector3i(i, j + up, k))):
						free = false
						break
				if free:
					some.append([Vector2i((lo.x + i) / every, (lo.z + k) / every), sky.low.y + (lo.y + j - 0.5) * sky.cell])
	return some


## How much of the circle round a square is the same floor (0 to 1), and how far under it on average this lies.
static func _look_round(floors: Dictionary[Vector2i, PackedFloat32Array], square: Vector2i, height: float) -> Vector2:
	var all: int = 0
	var same: int = 0
	var over: float = 0.0
	for dz: int in range(-ROUND, ROUND + 1):
		for dx: int in range(-ROUND, ROUND + 1):
			var far: float = sqrt(dx * dx + dz * dz)
			if far > ROUND + 0.3:
				continue
			all += 1
			var nearest: float = INF
			for other: float in floors.get(square + Vector2i(dx, dz), PackedFloat32Array()):
				if absf(other - height) < absf(nearest):
					nearest = other - height
			if absf(nearest) <= STEEP * far + STEP_UP:
				same += 1
				over += nearest
	return Vector2(float(same) / all, over / maxi(same, 1))


## How much there is at a place on a floor (the cave's space), 0 to 1.
func much_at(at: Vector3) -> float:
	var n: int = 2 * value_at(at + Vector3.UP)
	return float(texels[n]) / texels[n + 1] if n >= 0 and texels[n + 1] > 0 else 0.0


func _kind() -> StringName:
	return KIND


func _give() -> void:
	if _texture == null:
		_texture = _texture_of(texels, Image.FORMAT_RG8, 2)
	RenderingServer.global_shader_parameter_set(KIND, _texture)
