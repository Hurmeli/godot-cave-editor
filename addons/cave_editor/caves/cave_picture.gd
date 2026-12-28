class_name CavePicture
extends Node3D
## Something known of all of a cave's air, worked out by its bake, a value every STEP metres, for the
## shaders of what stands in it: how far the sky is (CaveDaylight), what light its rock throws back
## (CaveBounce), where loose ground lies (CaveEarth). Of each kind only one is given to them at a time: that of the cave nearest the camera.
## Drawn from nothing on a server without a picture.

const STEP: float = 2.0

## The corner of the first value, in the cave's space, and how many there are; x first, then y, then z.
@export var low: Vector3
@export var size: Vector3i

static var _all: Dictionary[StringName, Array] = {}
static var _shown: Dictionary[StringName, CavePicture] = {}


## The global uniform it goes to. With it go <kind>_place, the world to the picture (0 to 1), and
## <kind>_on.
func _kind() -> StringName:
	return &""


## Gives the shaders its textures.
func _give() -> void:
	pass


## Which value a place in the cave's space is in, -1 outside.
func value_at(at: Vector3) -> int:
	var t := Vector3i(((at - low) / STEP).floor())
	if t.x < 0 or t.y < 0 or t.z < 0 or t.x >= size.x or t.y >= size.y or t.z >= size.z:
		return -1
	return t.x + size.x * (t.y + size.y * t.z)


## Layers of values, so many bytes each, as a texture.
func _texture_of(values: PackedByteArray, format: Image.Format, each: int) -> ImageTexture3D:
	var layers: Array[Image] = []
	var bytes: int = size.x * size.y * each
	for z: int in size.z:
		layers.append(Image.create_from_data(size.x, size.y, false, format, values.slice(z * bytes, (z + 1) * bytes)))
	var texture := ImageTexture3D.new()
	texture.create(format, size.x, size.y, size.z, false, layers)
	return texture


func _enter_tree() -> void:
	_all.get_or_add(_kind(), []).append(self)


func _exit_tree() -> void:
	_all[_kind()].erase(self)
	if _shown.get(_kind()) == self:
		_shown.erase(_kind())
		RenderingServer.global_shader_parameter_set(_kind() + "_on", false)


func _process(_delta: float) -> void:
	if DisplayServer.get_name() == "headless":
		set_process(false)
		return
	var camera: Camera3D = get_viewport().get_camera_3d()
	var others: Array = _all[_kind()]
	if others[0] != self or camera == null:
		return  # one of them sees to it
	var nearest: CavePicture = null
	var least: float = INF
	for one: CavePicture in others:
		var at: Vector3 = one.global_transform.affine_inverse() * camera.global_position
		var away: float = at.distance_to(at.clamp(one.low, one.low + Vector3(one.size) * STEP))
		if away < least:
			least = away
			nearest = one
	if nearest != _shown.get(_kind()):
		_shown[_kind()] = nearest
		nearest._show()


func _show() -> void:
	_give()
	var place: Transform3D = Transform3D(Basis.from_scale(Vector3.ONE / (Vector3(size) * STEP))) * Transform3D(Basis.IDENTITY, -low) \
			* global_transform.affine_inverse()
	RenderingServer.global_shader_parameter_set(_kind() + "_place", place)
	RenderingServer.global_shader_parameter_set(_kind() + "_on", true)
