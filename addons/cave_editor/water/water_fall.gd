class_name WaterFall
extends Node3D
## Water, or lava, that has run over an edge and falls free: a white column
## that comes off the edge as wide as the river there and draws together, drops thrown up where it
## lands, and rings that run out from there. The bake puts it under the river's CaveWaterBody (CaveRiver).
## For the eye only: the player falls beside it as anywhere, and what is felt and heard at its foot
## is the water it falls into (WaterPool.churn). Each machine's own; nothing on a server without a
## picture.

const LOOK: Shader = preload("res://addons/cave_editor/water/water_fall.gdshader")
const LAVA_LOOK: Shader = preload("res://addons/cave_editor/water/lava_fall.gdshader")
const DROP: Shader = preload("res://addons/cave_editor/water/drop.gdshader")
const SPRAY: Shader = preload("res://addons/cave_editor/water/spray.gdshader")
const FALLS: float = 9.8
## It leaves the edge no slower than this (m/s), and faster than the river runs on the whole.
const LEAVES: float = 1.2
## Points down its length and round it, and how large the denser core in it is.
const ROWS: int = 56
const ROUND: int = 24
const CORE: float = 0.62
## It is drawn together this far down (metres), to this share of its width at the foot.
const DRAWN: float = 3.5
const NARROW: float = 0.7
## At the edge it is a sheet so thick (metres from its middle), just under the river's own surface.
const THIN: float = 0.06
## Its sides go so much less far out than its middle.
const HELD: float = 0.75
## So much water times so far (m4/s) is as loud as they get: 1.5 m3/s falling 20 m.
const ROARS: float = 30.0
## Drops in the air, and how fast they fly (m/s).
const DROPS: int = 260
const BLOBS: int = 90
const DROP_SPEED := Vector2(1.2, 4.6)
## Puffs of mist over its foot, how large they are (metres), and how long each hangs (seconds).
const PUFFS: int = 26
const PUFF: float = 2.6
const HANGS: float = 3.2
## A ring every so many steps of the physics, somewhere at its foot: how far from its middle (its
## share of the fall's width), how deep a dent (metres).
const RINGS: int = 3
const DENT := Vector2(0.55, 0.12)

## Where it lands and where it is going at the edge, both from here: the middle of the river's surface
## at the edge. How fast it leaves, how wide and deep the river is there, how much falls (m3/s).
@export var to := Vector3(1.0, -10.0, 0.0)
@export var way := Vector3.RIGHT
@export var leaves: float = 1.5
@export var wide: float = 2.0
@export var deep: float = 0.4
@export var carries: float = 1.0
## Lava falls: it glows, throws up blobs where it lands, and makes no mist.
@export var lava: bool = false

var _pool: CaveWaterBody
var _steps: int = 0


## How fast a river running so fast (m/s) leaves its edge.
static func leaves_at(speed: float) -> float:
	return maxf(speed * CaveRiverCourse.MIDDLE, LEAVES)


## How far from its middle a fall of so much water (m3/s) goes at its foot (metres).
static func foot(carries_: float) -> float:
	return clampf(0.55 * sqrt(carries_), 0.4, 2.5)


## How loud it is (0 to 1), by how much water falls (m3/s) and how far (metres).
static func loud(carries_: float, drop: float) -> float:
	return clampf(sqrt(carries_ * maxf(drop, 0.0) / ROARS), 0.15, 1.0)


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		set_physics_process(false)
		return
	var look := ShaderMaterial.new()
	look.shader = LAVA_LOOK if lava else LOOK
	if lava:
		look.set_shader_parameter("flows", CaveLava.FLOWS)
	var drawn := MeshInstance3D.new()
	drawn.name = "Column"
	drawn.mesh = column()
	drawn.material_override = look
	drawn.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	drawn.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	drawn.extra_cull_margin = 1.0
	add_child(drawn)
	if lava:
		set_physics_process(false)
		add_child(_make_blobs())
		return
	add_child(_make_drops())
	add_child(_make_spray())


func _physics_process(_delta: float) -> void:
	_steps += 1
	if _steps % RINGS != 0:
		return
	if not is_instance_valid(_pool):
		if _steps % 60 == 0:
			_pool = CaveWaterBody.here(get_tree(), global_transform * to)  # it may be streamed in later
		return
	var round_it := Vector2.from_angle(randf() * TAU) * sqrt(randf()) * foot(carries)
	var at: Vector3 = global_transform * to
	_pool.dent(Vector2(at.x, at.z) + round_it, foot(carries) * DENT.x, DENT.y)


## How far down and ahead it is, so long (seconds) after the edge.
func fallen(after: float) -> Vector2:
	var ahead: float = maxf(Vector2(to.x, to.z).length(), 0.1)
	return Vector2(0.5 * FALLS * after * after, ahead * (1.0 - exp(-leaves * after / ahead)))


## The column and its core. UV: once round it, the seconds since the edge; UV2: 1 for the core, how
## far down it is (0 to 1).
func column() -> ArrayMesh:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var places := PackedVector2Array()
	var indices := PackedInt32Array()
	var lasts: float = sqrt(2.0 * -to.y / FALLS)
	var ahead := Vector3(to.x, 0.0, to.z)
	ahead = ahead.normalized() if ahead.length() > 0.1 else way
	var aside: Vector3 = Vector3.UP.cross(way).normalized()
	var end: float = foot(carries)
	for core: int in 2:
		var share: float = CORE if core == 1 else 1.0
		var first: int = vertices.size()
		for row: int in ROWS + 1:
			var after: float = lasts * row / ROWS
			var at: Vector2 = fallen(after)
			var drawn: float = smoothstep(0.0, DRAWN, at.x)
			var radius: float = end * lerpf(NARROW, 1.0, at.x / -to.y)
			var half := Vector2(lerpf(wide * 0.5, radius, drawn), lerpf(THIN, radius, drawn)) * share
			var middle: Vector3 = ahead * at.y + Vector3.DOWN * (at.x + THIN)
			for n: int in ROUND + 1:
				var turn: float = TAU * n / ROUND
				var held: float = HELD * pow(cos(turn), 2.0) * (1.0 - drawn)  # the sides come off the edge slower
				vertices.append(middle + aside * cos(turn) * half.x + way * sin(turn) * half.y - ahead * at.y * held - Vector3.UP * held * THIN * 2.0)
				normals.append((aside * cos(turn) * half.y + way * sin(turn) * half.x).normalized())
				uvs.append(Vector2(float(n) / ROUND, after))
				places.append(Vector2(core, at.x / -to.y))
		for row: int in ROWS:
			for n: int in ROUND:
				var k: int = first + row * (ROUND + 1) + n
				indices.append_array([k, k + ROUND + 2, k + 1, k, k + ROUND + 1, k + ROUND + 2])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = places
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _make_drops() -> GPUParticles3D:
	var drops := GPUParticles3D.new()
	drops.name = "Drops"
	drops.position = to
	drops.amount = DROPS
	drops.lifetime = 0.95
	drops.visibility_aabb = AABB(Vector3(-5, -1, -5), Vector3(10, 5, 10))
	drops.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var flight := ParticleProcessMaterial.new()
	flight.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	flight.emission_ring_axis = Vector3.UP
	flight.emission_ring_height = 0.0
	flight.emission_ring_radius = foot(carries) * 1.15
	flight.emission_ring_inner_radius = foot(carries) * 0.3
	flight.direction = Vector3.UP
	flight.spread = 42.0
	flight.initial_velocity_min = DROP_SPEED.x
	flight.initial_velocity_max = DROP_SPEED.y
	flight.gravity = Vector3.DOWN * FALLS
	flight.scale_min = 0.4
	flight.scale_max = 1.6
	drops.process_material = flight
	var drop := QuadMesh.new()
	drop.size = Vector2(0.035, 0.035)
	var look := ShaderMaterial.new()
	look.shader = DROP
	look.set_shader_parameter("level", (global_transform * to).y)
	drop.material = look
	drops.draw_pass_1 = drop
	return drops


func _make_blobs() -> GPUParticles3D:
	var blobs: GPUParticles3D = CaveLava.particles(BLOBS, 0.9, 0.09)
	blobs.name = "Drops"
	blobs.position = to
	var flight: ParticleProcessMaterial = blobs.process_material
	flight.emission_ring_radius = foot(carries) * 1.1
	flight.spread = 40.0
	flight.initial_velocity_min = DROP_SPEED.x
	flight.initial_velocity_max = DROP_SPEED.y
	flight.gravity = Vector3.DOWN * FALLS
	return blobs


func _make_spray() -> GPUParticles3D:
	var spray := GPUParticles3D.new()
	spray.name = "Spray"
	spray.position = to + Vector3.UP * 0.3
	spray.amount = PUFFS
	spray.lifetime = HANGS
	spray.preprocess = HANGS
	spray.visibility_aabb = AABB(Vector3(-6, -2, -6), Vector3(12, 8, 12))
	spray.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var drift := ParticleProcessMaterial.new()
	drift.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	drift.emission_sphere_radius = foot(carries)
	drift.direction = Vector3.UP
	drift.spread = 70.0
	drift.initial_velocity_min = 0.4
	drift.initial_velocity_max = 1.3
	drift.damping_min = 0.3
	drift.damping_max = 0.5
	drift.gravity = Vector3.ZERO
	drift.scale_min = 0.6
	drift.scale_max = 1.2
	var fades := Gradient.new()
	fades.offsets = PackedFloat32Array([0.0, 0.25, 1.0])
	fades.colors = PackedColorArray([Color(1, 1, 1, 0), Color.WHITE, Color(1, 1, 1, 0)])
	var ramp := GradientTexture1D.new()
	ramp.gradient = fades
	drift.color_ramp = ramp
	spray.process_material = drift
	var puff := QuadMesh.new()
	puff.size = Vector2.ONE * PUFF * clampf(foot(carries), 0.6, 1.6)
	var look := ShaderMaterial.new()
	look.shader = SPRAY
	look.set_shader_parameter("level", (global_transform * to).y)
	puff.material = look
	spray.draw_pass_1 = puff
	return spray
