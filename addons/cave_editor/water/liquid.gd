class_name CaveLiquid
extends Node3D
## What fills a pool in a level: water (CaveWaterBody) or lava (CaveLava). Where it is, how deep, how high it
## stands and how it runs, on every machine, a server without a picture too. The pool itself
## (WaterPool) was poured by a bake, or as the level started.

## A current at the bed is this share of what it is above.
const BY_THE_BED: float = 0.4

## Where it is, in this node's space (its surface at the node's height). Set before it enters the
## tree.
@export var pool: WaterPool
## The drawn surface; made from the pool if there is none.
@export var surface: Mesh

## The pool as it lies in the world.
var _land: WaterPool
var _picture: ImageTexture


func _ready() -> void:
	_land = pool.placed(global_transform)


## The deepest a creature walks into it on its own (metres); less than 0: not that near.
func wades() -> float:
	return ShallowNavmesh.WADES


## How deep it is at (x, z) of the world, whatever is there; 0 or less: none.
func bed_at(x: float, z: float) -> float:
	return _land.depth_at(x, z)


## How far under its surface the rock over it is at (x, z), 0 where there is air.
func roof_at(x: float, z: float) -> float:
	return _land.roof_at(x, z)


## The height of its still surface at (x, z): everywhere the same but where it flows.
func level_at(x: float, z: float) -> float:
	return global_position.y + (_land.rise_at(x, z) if _land != null and _land.flowing() else 0.0)


## The current at a point in it: over the bed it drags along it.
func flow_at(at: Vector3) -> Vector3:
	if not _land.flowing():
		return Vector3.ZERO
	var flow: Vector2 = _land.flow_at(at.x, at.z)
	var over_bed: float = 1.0 - clampf((level_at(at.x, at.z) - at.y) / maxf(bed_at(at.x, at.z), 0.1), 0.0, 1.0)
	return Vector3(flow.x, 0.0, flow.y) * lerpf(BY_THE_BED, 1.0, smoothstep(0.0, 0.7, over_bed))


## How far under its surface a point is, 0 if it is not in it.
func deep_at(at: Vector3) -> float:
	var under: float = level_at(at.x, at.z) - at.y
	return under if under > 0.0 and _land != null and _land.holds(at.x, at.z, under) else 0.0


## The nearest of its shore to a point, where it lies still or, if asked for, where it runs, no further
## than `reach` (metres); INF if there is none.
func shore_near(at: Vector3, reach: float, runs: bool = false) -> Vector3:
	if _land == null or not _land.box().grow(reach).has_point(Vector2(at.x, at.z)):
		return Vector3.INF
	var wet: bool = _land.depth_at(at.x, at.z) > 0.0
	var nearest: float = reach
	var found := Vector3.INF
	for turn: int in 24:
		var way := Vector3.RIGHT.rotated(Vector3.UP, TAU * turn / 24.0)
		var far: float = 0.0
		while far < nearest:
			far += maxf(_land.cell, 0.5)
			if (_land.depth_at(at.x + way.x * far, at.z + way.z * far) > 0.0) != wet:
				var there: Vector3 = Vector3(at.x, 0.0, at.z) + way * far
				if (_land.flowing() and _land.open_at(there.x, there.z) <= 0.7) == runs:
					nearest = far
					found = Vector3(there.x, level_at(there.x, there.z), there.z)
				break
	return found


## Whether it runs.
func flowing() -> bool:
	return _land != null and _land.flowing()


## Draws its surface with this look, which is told where the pool lies and how it runs.
func _draw_surface(look: ShaderMaterial) -> void:
	_picture = ImageTexture.create_from_image(_land.image())
	var box: Rect2 = _land.box()
	look.set_shader_parameter("pool", _picture)
	look.set_shader_parameter("pool_corner", box.position)
	look.set_shader_parameter("pool_size", box.size)
	if _land.flowing():
		look.set_shader_parameter("flowing", true)
		look.set_shader_parameter("current", ImageTexture.create_from_image(_land.current()))
	var drawn := MeshInstance3D.new()
	drawn.name = "Surface"
	drawn.mesh = surface if surface != null else pool.surface()
	drawn.material_override = look
	drawn.extra_cull_margin = 1.0
	drawn.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	drawn.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(drawn)
