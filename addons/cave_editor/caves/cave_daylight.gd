class_name CaveDaylight
extends CavePicture
## How far the open sky is through a cave's air, a value every STEP metres, for the rock
## shader (daylight.gdshaderinc), which keeps daylight off rock deep in a cave. A cell of
## the cave's own (daylight.scn), streamed like its rock; only the picture of the cave
## nearest the camera is used. Nothing on a server.

const KIND: StringName = &"cave_daylight"
## Distances are kept up to this many metres (daylight.gdshaderinc: 64).
const FARTHEST: float = 64.0
## Loads and unloads within these distances of the cave.
const RADII := Vector2(100.0, 130.0)

## Two bytes a texel: the distance (255 is FARTHEST) times the
## share of the texel that is air, and that share.
@export var texels: PackedByteArray = []

var _texture: ImageTexture3D = null


## From the air of a whole cave, out to its grid's sides. The distances in sky are daylight's
## afterwards.
static func from_sky(sky: CaveSky) -> CaveDaylight:
	sky.spread_daylight()
	var made := CaveDaylight.new()
	made.name = "Daylight"
	made.low = sky.low
	made.size = Vector3i((Vector3(sky.whole) * sky.cell / STEP).ceil())
	var slices: Array[PackedByteArray] = []
	slices.resize(made.size.z)
	var task: int = WorkerThreadPool.add_group_task(func(z: int) -> void: slices[z] = _slice(sky, made.size, z), made.size.z)
	WorkerThreadPool.wait_for_group_task_completion(task)
	for slice: PackedByteArray in slices:
		made.texels.append_array(slice)
	return made


## One layer of texels: each from the grid's points a metre apart in it.
static func _slice(sky: CaveSky, across: Vector3i, z: int) -> PackedByteArray:
	var slice := PackedByteArray()
	slice.resize(across.x * across.y * 2)
	var n: int = 0
	for y: int in across.y:
		for x: int in across.x:
			var air: int = 0
			var metres: float = 0.0
			for k: int in 8:
				var p: Vector3 = (Vector3(x, y, z) + Vector3(0.25 + 0.5 * (k & 1), 0.25 + 0.5 * ((k >> 1) & 1), 0.25 + 0.5 * (k >> 2))) * STEP
				var g := Vector3i((p / sky.cell).floor()).min(sky.whole - Vector3i.ONE)
				if sky.is_air(g):
					var steps: int = sky.at(g)
					air += 1
					metres += FARTHEST if steps < 0 else minf(steps * sky.cell, FARTHEST)
			slice[n] = roundi(metres / FARTHEST / 8.0 * 255.0)
			slice[n + 1] = roundi(air / 8.0 * 255.0)
			n += 2
	return slice


## Metres to the open sky from a place in the cave's space, by the texel it is in; 0 in
## rock and outside.
func metres_at(at: Vector3) -> float:
	var n: int = 2 * value_at(at)
	if n < 0:
		return 0.0
	return FARTHEST * texels[n] / texels[n + 1] if texels[n + 1] > 0 else 0.0


## The same from a place in the world, in the cave that is loaded there; 0 in none.
static func metres_in_world(at: Vector3) -> float:
	for cave: CaveDaylight in _all.get(KIND, []):
		var metres: float = cave.metres_at(cave.global_transform.affine_inverse() * at)
		if metres > 0.0:
			return metres
	return 0.0


func _kind() -> StringName:
	return KIND


func _give() -> void:
	if _texture == null:
		_texture = _texture_of(texels, Image.FORMAT_RG8, 2)
	RenderingServer.global_shader_parameter_set(KIND, _texture)
