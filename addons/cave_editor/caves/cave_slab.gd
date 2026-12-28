@tool
class_name CaveSlab
extends Node3D
## A slab of cooled crust afloat on a cave's lava, which sinks slowly under whoever stands on it
## (LavaSlab). Place it over the lava (a CaveWater or CaveRiver with
## `lava` on), under the CaveRock, its height near the lava's: the bake lays it on it. The larger, the
## slower it sinks. In the game this node itself shows nothing.

## So far over or under the lava it may stand (metres).
const NEAR: float = 3.0

## How long (x) and wide (z), about, in metres.
@export var size := Vector2(3.0, 2.5):
	set(value):
		size = value.clampf(1.0, 12.0)
		_preview()
## Picks how it broke: no two need be alike.
@export var look_seed: int = 1:
	set(value):
		look_seed = value
		_preview()

var _shown: MeshInstance3D


func _ready() -> void:
	_preview()


func _preview() -> void:
	if not Engine.is_editor_hint() or not is_inside_tree():
		return
	if _shown == null:
		_shown = MeshInstance3D.new()
		var dark := StandardMaterial3D.new()
		dark.albedo_color = Color(0.12, 0.09, 0.09)
		_shown.material_override = dark
		_shown.position.y = LavaSlab.RIDES
		add_child(_shown, false, Node.INTERNAL_MODE_BACK)
	_shown.mesh = LavaSlab.shape_of(LavaSlab.broken(size, look_seed))


## The edges of a cave's slabs that lie on this pool, for the bake.
static func on(rock: CaveRock, pool: WaterPool) -> Array[PackedVector2Array]:
	var found: Array[PackedVector2Array] = []
	for node: Node in rock.find_children("*", "CaveSlab", true, false):
		var place: Transform3D = rock._to_cave(node)
		var at: Vector3 = place.origin
		if pool.depth_at(at.x, at.z) <= 0.0 or absf(at.y - pool.level - pool.rise_at(at.x, at.z)) > NEAR:
			continue
		var edge := PackedVector2Array()
		var ashore: int = 0
		for corner: Vector2 in LavaSlab.broken((node as CaveSlab).size, (node as CaveSlab).look_seed):
			var there: Vector3 = place * Vector3(corner.x, 0.0, corner.y)
			edge.append(Vector2(there.x, there.z))
			ashore += int(pool.depth_at(there.x, there.z) <= 0.0)
		if ashore > 0:
			push_warning("[cave bake] %s lies partly on rock" % node.name)
		found.append(edge)
	return found
