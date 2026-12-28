@tool
extends MeshInstance3D
## A small terrain made by a script, for example_terrain.tscn: some hills, with a hole where the cave comes out.
## Two things in it are of use to a terrain of your own: `get_height`, which the cave's bake reads (without it the
## bake goes by the mesh), and `leaves_out`, by which the hole is cut.

## Metres from one corner to the other, and from one point to the next.
const WIDE: int = 180
const STEP: int = 1

@export_node_path("Node3D") var cave: NodePath


func _ready() -> void:
	make()
	var rock := get_node_or_null(cave) as CaveRock
	if rock != null:
		rock.loaded.connect(make)  # it was baked: another hole


## The mesh is made anew each time the scene is opened: saved with it, it would only make the file a thousand times larger.
func _validate_property(property: Dictionary) -> void:
	if property.name == "mesh":
		property.usage &= ~PROPERTY_USAGE_STORAGE


## How high the ground is at a place in the world.
func get_height(at: Vector3) -> float:
	var hill: float = 9.0 * exp(-Vector2(at.x + 2.0, at.z + 20.0).length_squared() / 330.0)
	var far: float = smoothstep(45.0, 90.0, Vector2(at.x, at.z + 20.0).length())
	return hill + 0.7 * sin(at.x * 0.13) * cos(at.z * 0.11) + far * (5.0 + 3.0 * sin(at.x * 0.07 + 1.0) + 2.0 * cos(at.z * 0.09))


func make() -> void:
	var rock := get_node_or_null(cave) as CaveRock
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half: int = WIDE / 2
	for z: int in range(-half - 20, half - 20, STEP):
		for x: int in range(-half, half, STEP):
			var corners: Array[Vector3] = [Vector3(x, 0, z), Vector3(x + STEP, 0, z), Vector3(x + STEP, 0, z + STEP), Vector3(x, 0, z + STEP)]
			if rock != null and corners.any(rock.leaves_out):
				continue
			for n: int in 4:
				corners[n].y = get_height(corners[n])
			for n: int in [0, 1, 2, 0, 2, 3]:
				tool.add_vertex(corners[n])
	tool.index()
	tool.generate_normals()
	mesh = tool.commit()
	for old: Node in get_children(true):
		old.free()
	if not Engine.is_editor_hint():
		create_trimesh_collision()
