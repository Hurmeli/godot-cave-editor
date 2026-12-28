class_name CavePick
extends RefCounted
## Which shape of a cave a line meets, as they are drawn in the editor (each one's preview): for the cave
## editor, where a click picks a room or a passage. Godot itself finds only a curve's line that way. A water is picked
## by its surface (CaveWaterView).

const PREVIEWS: Array[StringName] = [&"cave_shape_previews", CaveWaterView.GROUP]


## The shapes under the cave that a line meets, the nearest first; a pillar before the rooms, through
## whose walls it is seen. All in the world's space.
static func under(cave: Node3D, from: Vector3, along: Vector3) -> Array[Node3D]:
	var met: Array[Array] = []  # [is no pillar, how far, the shape]
	var previews: Array[Node] = []
	for group: StringName in PREVIEWS:
		previews.append_array(cave.get_tree().get_nodes_in_group(group))
	for preview: MeshInstance3D in previews:
		var shape := preview.get_parent() as Node3D
		if shape == null or not cave.is_ancestor_of(shape) or not preview.is_visible_in_tree() or preview.mesh == null:
			continue
		var to_preview: Transform3D = preview.global_transform.affine_inverse()
		var start: Vector3 = to_preview * from
		var way: Vector3 = (to_preview.basis * along).normalized()
		var box: AABB = preview.mesh.get_aabb().grow(0.05)
		if not box.has_point(start) and box.intersects_ray(start, way) == null:
			continue
		var triangles: TriangleMesh = preview.mesh.generate_triangle_mesh()
		var hit: Dictionary = triangles.intersect_ray(start, way) if triangles != null else {}
		if hit.is_empty() and shape is CavePillar:  # drawn open at its ends: seen from over it
			var middle := AABB(box.position + box.size * Vector3(0.2, 0.0, 0.2), box.size * Vector3(0.6, 1.0, 0.6))
			var enters: Variant = middle.intersects_ray(start, way)
			if enters != null:
				hit = {"position": enters}
		if hit.is_empty() and shape is CaveRoom:  # between its roof and its walls, and no floor is drawn
			var floor_at: Vector3 = (shape as CaveRoom).floor_crossed(start, way)
			if not is_nan(floor_at.x):
				hit = {"position": floor_at}
		if not hit.is_empty():
			met.append([not shape is CavePillar, from.distance_to(preview.global_transform * (hit["position"] as Vector3)), shape])
	met.sort_custom(func(a: Array, b: Array) -> bool: return a[1] < b[1] if a[0] == b[0] else not a[0])
	var found: Array[Node3D] = []
	for one: Array in met:
		found.append(one[2])
	return found


## What a shape is drawn with.
static func previews_of(shape: Node3D) -> Array[MeshInstance3D]:
	var found: Array[MeshInstance3D] = []
	for child: Node in shape.get_children(true):
		if child is MeshInstance3D and PREVIEWS.any(func(group: StringName) -> bool: return child.is_in_group(group)):
			found.append(child)
	return found


## The one after the last picked, so that clicking again in the same place goes on to what is behind it;
## null if there is none.
static func next(found: Array[Node3D], last: Node3D) -> Node3D:
	return null if found.is_empty() else found[(found.find(last) + 1) % found.size()]
