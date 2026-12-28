class_name CaveRipples
extends RefCounted
## The rings that whoever moves in the water makes, on a square of it round the camera, worked
## out on the graphics card (ripples.glsl). CaveWaterBody keeps one while the camera is near it. Each
## machine has its own, and nothing depends on them.

## Loaded when first needed: in a project just opened it is not imported yet when the scripts are read.
const STEP: String = "res://addons/cave_editor/water/ripples.glsl"
## Cells along the square's side, and their width (metres).
const CELLS: int = 512
const CELL: float = 0.0625
const SIDE: float = CELLS * CELL
## How quickly rings spread (0.5 is the most that holds together), die down, and leave no foam.
const STIFF: float = 0.2
const DAMP: float = 0.9965
const FOAM_STAYS: float = 0.975
## Bodies and splashes a step at most.
const MOST: int = 32

## The square's corner (x, z).
var corner := Vector2.ZERO

var _pool_box: Rect2
var _pool_picture: Texture2D
var _device: RenderingDevice
var _shader: RID
var _pipeline: RID
var _maps: Array[RID] = []
var _sampler: RID
var _bodies: RID
var _sets: Array[RID] = []
var _shown: Array[Texture2DRD] = [Texture2DRD.new(), Texture2DRD.new()]
var _turn: int = 0
var _at := Vector2i.ZERO  # the corner in cells
var _placed: bool = false


## On water with this picture of its depths (WaterPool.image), lying in `box`.
func _init(picture: Texture2D, box: Rect2) -> void:
	_pool_picture = picture
	_pool_box = box
	RenderingServer.call_on_render_thread(_make.bind(load(STEP)))


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _device != null:
		for shown: Texture2DRD in _shown:
			shown.texture_rd_rid = RID()
		RenderingServer.call_on_render_thread(_free_all.bind(_device, _sets + [_pipeline, _shader, _bodies, _sampler] + _maps))


static func _free_all(device: RenderingDevice, made: Array) -> void:
	for rid: RID in made:
		if rid.is_valid():
			device.free_rid(rid)


## One step with the square round `middle`. `bodies`: [where it was, where it is (x, z), its
## radius, how far it presses the water down] (metres); a splash was nowhere: its first is INF.
func step(middle: Vector2, bodies: Array[Array]) -> void:
	if _sets.is_empty():
		return
	var at := Vector2i((middle / CELL).floor()) - Vector2i.ONE * (CELLS / 2)
	var moved: Vector2i = at - _at if _placed else Vector2i.ONE * CELLS
	_at = at
	_placed = true
	corner = Vector2(at) * CELL
	var numbers := PackedFloat32Array()
	for body: Array in bodies.slice(0, MOST):
		var before: Vector2 = body[0]
		var now: Vector2 = (body[1] - corner) / CELL
		var pressed: float = body[3]
		if before.is_finite():
			before = (before - corner) / CELL
			numbers.append_array([before.x, before.y, body[2] / CELL, pressed])
		else:
			numbers.append_array([0.0, 0.0, 1.0, 0.0])
		numbers.append_array([now.x, now.y, body[2] / CELL, pressed])
	var count: int = numbers.size() / 8
	var from: Vector2 = (corner - _pool_box.position) / _pool_box.size
	var width: Vector2 = Vector2.ONE * CELL / _pool_box.size
	var push := PackedFloat32Array([from.x, from.y, width.x, width.y]).to_byte_array()
	push.append_array(PackedInt32Array([moved.x, moved.y, CELLS, count]).to_byte_array())
	push.append_array(PackedFloat32Array([STIFF, DAMP, FOAM_STAYS, 0.0]).to_byte_array())
	RenderingServer.call_on_render_thread(_step.bind(numbers.to_byte_array(), push, _turn))
	_turn = 1 - _turn


## The rings as they are now, for the water's shader.
func picture() -> Texture2D:
	return _shown[_turn]


func _make(program: RDShaderFile) -> void:
	_device = RenderingServer.get_rendering_device()
	if _device == null:
		return
	var pool: RID = RenderingServer.texture_get_rd_texture(_pool_picture.get_rid())
	_shader = _device.shader_create_from_spirv(program.get_spirv())
	_pipeline = _device.compute_pipeline_create(_shader)
	var format := RDTextureFormat.new()
	format.width = CELLS
	format.height = CELLS
	format.format = RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT
	format.usage_bits = RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT \
			| RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT
	for k: int in 2:
		var map: RID = _device.texture_create(format, RDTextureView.new())
		_device.texture_clear(map, Color(0, 0, 0, 0), 0, 1, 0, 1)
		_maps.append(map)
		_shown[k].texture_rd_rid = map
	var smooth := RDSamplerState.new()
	smooth.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	smooth.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	_sampler = _device.sampler_create(smooth)
	_bodies = _device.storage_buffer_create(MOST * 32)
	for k: int in 2:
		var uniforms: Array[RDUniform] = []
		for n: int in 4:
			var uniform := RDUniform.new()
			uniform.binding = n
			match n:
				0, 1:
					uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
					uniform.add_id(_maps[k if n == 0 else 1 - k])
				2:
					uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
					uniform.add_id(_sampler)
					uniform.add_id(pool)
				3:
					uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
					uniform.add_id(_bodies)
			uniforms.append(uniform)
		_sets.append(_device.uniform_set_create(uniforms, _shader, 0))


func _step(bodies: PackedByteArray, push: PackedByteArray, turn: int) -> void:
	if not bodies.is_empty():
		_device.buffer_update(_bodies, 0, bodies.size(), bodies)
	var list: int = _device.compute_list_begin()
	_device.compute_list_bind_compute_pipeline(list, _pipeline)
	_device.compute_list_bind_uniform_set(list, _sets[turn], 0)
	_device.compute_list_set_push_constant(list, push, push.size())
	_device.compute_list_dispatch(list, CELLS / 8, CELLS / 8, 1)
	_device.compute_list_end()
