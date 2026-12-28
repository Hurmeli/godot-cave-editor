class_name Vapour
extends Node3D
## Clouds that stand in one place: steam where water meets lava (CaveSteam), spray at the foot of a river's
## falls (FallSpray). They hide whoever is in one or behind it from creatures, as fog does (between;
## Visibility), on a server without a picture too. What stands somewhere calls add_cloud.
##
## In the group "vapour".

const CLOUDS: StringName = &"vapour"
const FOG: Shader = preload("res://addons/cave_editor/water/steam.gdshader")
const PUFF: Shader = preload("res://addons/cave_editor/water/spray.gdshader")
## Puffs that rise in each, for how long (seconds), how large (metres).
const PUFFS: int = 16
const LASTS: float = 5.5
const PUFF_WIDE: float = 3.2

## How thick a cloud is in its middle (per metre), as Weather's haze is: to nothing at its edge. And its
## puffs, how much of what is behind one they take.
var thick: float = 0.5
## How much of that is drawn as fog; the rest of it is what the puffs take.
var fogs: float = 1.0
var puff_thick: float = 0.2
## Light of its own, its puffs' colour, and how much of the sky's light falls on them (none in a cave).
var pale := Vector3.ZERO
var tint := Vector3.ONE
var sky: float = 0.0
## Which way the puffs go, and how far they stray from it (degrees).
var goes := Vector3.UP
var strays: float = 16.0
## How many in each cloud at the most, how large (metres), and whether they are ragged (0 to 1).
var puffs_in: int = PUFFS
var puff_wide: float = PUFF_WIDE
var torn: float = 0.0

## Of each: its middle in the world, and its radii (metres), across and up.
var _middles := PackedVector3Array()
var _radii := PackedVector2Array()


func _ready() -> void:
	add_to_group(CLOUDS)


## One that stands at a place in this node's space, once it is in the tree: its lowest part is under what
## it stands on. `share`: how many puffs, and how large (0 to 1).
func add_cloud(at: Vector3, radii: Vector2, share: float) -> void:
	var middle: Vector3 = to_global(at) + Vector3.UP * radii.y * 0.65
	_middles.append(middle)
	_radii.append(radii)
	if DisplayServer.get_name() != "headless":
		_draw_cloud(at, middle, radii, share)


## How much of it is on the way between two points: thickness times metres.
static func between(tree: SceneTree, a: Vector3, b: Vector3) -> float:
	var sum: float = 0.0
	for vapour: Vapour in tree.get_nodes_in_group(CLOUDS):
		for k: int in vapour._middles.size():
			sum += _through(vapour._middles[k], vapour._radii[k], a, b) * vapour.thick
	return sum


## The same through one cloud, an ellipsoid whose thickness falls from its middle to nothing at its
## edge as 1 - r^2.
static func _through(middle: Vector3, radii: Vector2, a: Vector3, b: Vector3) -> float:
	var flat := Vector3(1.0 / radii.x, 1.0 / radii.y, 1.0 / radii.x)
	var p: Vector3 = (a - middle) * flat
	var d: Vector3 = (b - middle) * flat - p
	var long: float = d.length_squared()
	if long < 1e-8:
		return 0.0
	# r^2 along the way, t from 0 to 1: closest at `on`, and inside for `half` to either side.
	var on: float = -p.dot(d) / long
	var off: float = 1.0 - (p + d * on).length_squared()
	if off <= 0.0:
		return 0.0
	var half: float = sqrt(off / long)
	var from: float = clampf(-on, -half, half)
	var to: float = clampf(1.0 - on, -half, half)
	return a.distance_to(b) * maxf(off * (to - from) - long * (pow(to, 3.0) - pow(from, 3.0)) / 3.0, 0.0)


## How thick it is at a point (per metre).
static func thick_at(tree: SceneTree, at: Vector3) -> float:
	var most: float = 0.0
	for vapour: Vapour in tree.get_nodes_in_group(CLOUDS):
		for k: int in vapour._middles.size():
			var off: Vector3 = at - vapour._middles[k]
			most += vapour.thick * maxf(1.0 - Vector2(off.x, off.z).length_squared() / pow(vapour._radii[k].x, 2.0) - pow(off.y / vapour._radii[k].y, 2.0), 0.0)
	return most


func _draw_cloud(at: Vector3, middle: Vector3, radii: Vector2, share: float) -> void:
	var cloud := FogVolume.new()
	cloud.shape = RenderingServer.FOG_VOLUME_SHAPE_ELLIPSOID
	cloud.size = Vector3(radii.x, radii.y, radii.x) * 2.0
	var look := ShaderMaterial.new()
	look.shader = FOG
	look.set_shader_parameter("thick", thick * fogs)
	look.set_shader_parameter("pale", pale)
	cloud.material = look
	add_child(cloud)
	cloud.global_position = middle
	var puffs := GPUParticles3D.new()
	puffs.amount = maxi(roundi(puffs_in * lerpf(0.5, 1.0, share)), 1)
	puffs.lifetime = LASTS
	puffs.preprocess = LASTS
	puffs.visibility_aabb = AABB(Vector3(-12, -2, -12), Vector3(24, 20, 24))
	puffs.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var drift := ParticleProcessMaterial.new()
	drift.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	drift.emission_sphere_radius = radii.x * 0.45
	drift.direction = goes
	drift.spread = strays
	drift.initial_velocity_min = radii.y * 0.16
	drift.initial_velocity_max = radii.y * 0.3
	drift.gravity = Vector3.ZERO
	drift.angle_min = 0.0
	drift.angle_max = 360.0
	drift.scale_min = 0.5
	drift.scale_max = 1.0
	var grows := Curve.new()
	grows.add_point(Vector2(0.0, 0.35))
	grows.add_point(Vector2(1.0, 1.0))
	var growth := CurveTexture.new()
	growth.curve = grows
	drift.scale_curve = growth
	var fades := Gradient.new()
	fades.offsets = PackedFloat32Array([0.0, 0.12, 0.5, 1.0])
	fades.colors = PackedColorArray([Color(1, 1, 1, 0), Color.WHITE, Color(1, 1, 1, 0.6), Color(1, 1, 1, 0)])
	var ramp := GradientTexture1D.new()
	ramp.gradient = fades
	drift.color_ramp = ramp
	puffs.process_material = drift
	var puff := QuadMesh.new()
	puff.size = Vector2.ONE * puff_wide * lerpf(0.6, 1.0, share)
	var soft := ShaderMaterial.new()
	soft.shader = PUFF
	soft.set_shader_parameter("thick", puff_thick)
	soft.set_shader_parameter("tint", tint)
	soft.set_shader_parameter("sky", sky)
	soft.set_shader_parameter("level", to_global(at).y)
	soft.set_shader_parameter("torn", torn)
	puff.material = soft
	puffs.draw_pass_1 = puff
	puffs.position = at + Vector3.UP * 0.3
	add_child(puffs)
